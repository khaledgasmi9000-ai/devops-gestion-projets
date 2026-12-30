#!/usr/bin/env bash
# Starts SonarQube and connects it with Jenkins: plugins, tools, token, webhook, jobs. Safe to run again.
# In WSL:  sudo bash /mnt/d/Personal/devops/projet/setup/configure_jenkins_sonar.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); PROJET=$(dirname "$HERE")
HOST_IP=172.17.0.1
GIT_URL=${GIT_URL:-git://localhost/projet.git}   # later: GIT_URL=https://github.com/<you>/<repo>.git
CREDS=/root/devops-credentials.txt; touch $CREDS; chmod 600 $CREDS
step() { echo; echo "=== $* ($(date +%T))"; }

step "SonarQube container"
docker inspect sonarqube >/dev/null 2>&1 || docker run -d --name sonarqube -p 9000:9000 \
  -v sonarqube-data:/opt/sonarqube/data -v sonarqube-extensions:/opt/sonarqube/extensions sonarqube >/dev/null
docker start sonarqube >/dev/null

step "Jenkins plugins"
if [ ! -d /var/lib/jenkins/plugins/blueocean ]; then
  tag=$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/jenkinsci/plugin-installation-manager-tool/releases/latest | sed 's#.*/tag/##')
  curl -fsSLo /tmp/jpm.jar "https://github.com/jenkinsci/plugin-installation-manager-tool/releases/download/$tag/jenkins-plugin-manager-$tag.jar"
  systemctl stop jenkins
  java -jar /tmp/jpm.jar --war /usr/share/java/jenkins.war -d /var/lib/jenkins/plugins --plugins \
    workflow-aggregator git github-branch-source junit credentials-binding plain-credentials \
    sonar prometheus blueocean docker-workflow pipeline-stage-view timestamper > /tmp/jpm.log 2>&1 || { tail -20 /tmp/jpm.log; exit 1; }
  chown -R jenkins:jenkins /var/lib/jenkins/plugins; rm /tmp/jpm.jar
  systemctl start jenkins
fi

# Unstable connection: Maven gives up on a dead download after 60 s and retries, instead of waiting 30 minutes
echo 'MAVEN_OPTS="$MAVEN_OPTS -Dmaven.wagon.http.readTimeout=60000 -Dmaven.wagon.http.connectTimeout=20000 -Dmaven.wagon.http.retryHandler.count=5 -Dmaven.wagon.http.retryHandler.requestSentEnabled=true"' > /var/lib/jenkins/.mavenrc
chown jenkins:jenkins /var/lib/jenkins/.mavenrc

step "Waiting for SonarQube and Jenkins"
for i in $(seq 120); do curl -s localhost:9000/api/system/status | grep -q '"UP"' && break; sleep 2; done
for i in $(seq 60); do [ "$(curl -s -o /dev/null -w '%{http_code}' localhost:8080/login)" = 200 ] && break; sleep 2; done
curl -s localhost:9000/api/system/status; echo

step "SonarQube password, token and webhook"
if ! grep -q '^SONAR_PASSWORD=' $CREDS; then
  p="Sonar-$(openssl rand -hex 8)!"
  curl -fsS -u admin:admin -X POST localhost:9000/api/users/change_password --data-urlencode login=admin --data-urlencode previousPassword=admin --data-urlencode "password=$p"
  echo "SONAR_PASSWORD=$p" >> $CREDS
fi
. $CREDS
sq() { curl -fsS -u "admin:$SONAR_PASSWORD" "$@"; }
# Reuse the saved token while it is valid, so running this again does not break a pipeline in progress
if [ -z "${SONAR_TOKEN:-}" ] || ! curl -s -u "$SONAR_TOKEN:" localhost:9000/api/authentication/validate | grep -q '"valid":true'; then
  sq -X POST localhost:9000/api/user_tokens/revoke -d name=jenkins >/dev/null || true
  SONAR_TOKEN=$(sq -X POST localhost:9000/api/user_tokens/generate -d name=jenkins | sed 's/.*"token":"\([^"]*\)".*/\1/')
  sed -i '/^SONAR_TOKEN=/d' $CREDS; echo "SONAR_TOKEN=$SONAR_TOKEN" >> $CREDS
fi
TOKEN=$SONAR_TOKEN
# SonarQube blocks webhooks to private addresses: allow only the Jenkins address, keep the protection on
sq -X POST localhost:9000/api/settings/set -d key=sonar.validateWebhooks.allowedAddresses -d values=$HOST_IP
sq localhost:9000/api/webhooks/list | grep -q sonarqube-webhook || \
  sq -X POST localhost:9000/api/webhooks/create -d name=jenkins --data-urlencode "url=http://$HOST_IP:8080/sonarqube-webhook/" >/dev/null

step "Jenkins configuration"
JPASS=${JENKINS_PASSWORD:-$(cat /var/lib/jenkins/secrets/initialAdminPassword)}
[ -f /tmp/kubeconfig ] || echo "" > /tmp/kubeconfig
cat > /tmp/conf.groovy <<G
import jenkins.model.*
import hudson.model.*
import hudson.util.Secret
import com.cloudbees.plugins.credentials.*
import com.cloudbees.plugins.credentials.domains.Domain
import org.jenkinsci.plugins.plaincredentials.impl.*
import org.jenkinsci.plugins.workflow.job.WorkflowJob
import org.jenkinsci.plugins.workflow.cps.*
import hudson.plugins.sonar.*
import hudson.plugins.sonar.model.TriggersConfig
def j = Jenkins.get()
j.getDescriptorByType(JDK.DescriptorImpl).setInstallations(new JDK('JAVA_HOME', '/usr/lib/jvm/java-21-openjdk-amd64/'))
j.getDescriptorByType(hudson.tasks.Maven.DescriptorImpl).setInstallations(new hudson.tasks.Maven.MavenInstallation('M2_HOME', '/usr/share/maven', []))
def loc = JenkinsLocationConfiguration.get(); if (!loc.url) { loc.url = 'http://localhost:8080/'; loc.save() }
def store = SystemCredentialsProvider.instance.store
def put = { c -> def old = store.getCredentials(Domain.global()).find { it.id == c.id }
  old ? store.updateCredentials(Domain.global(), old, c) : store.addCredentials(Domain.global(), c) }
put(new StringCredentialsImpl(CredentialsScope.GLOBAL, 'sonar-token', 'SonarQube token', Secret.fromString('$TOKEN')))
def kube = new File('/tmp/kubeconfig')
if (kube.length() > 1) put(new FileCredentialsImpl(CredentialsScope.GLOBAL, 'kubeconfig', 'Minikube kubeconfig', 'kubeconfig', SecretBytes.fromBytes(kube.bytes)))
def sonar = j.getDescriptorByType(SonarGlobalConfiguration)
sonar.setInstallations(new SonarInstallation('SonarQube', 'http://localhost:9000', 'sonar-token', null, null, null, null, null, new TriggersConfig()))
sonar.setBuildWrapperEnabled(true); sonar.save()
['FirstPipeline', 'Pipeline-SonarQube'].each { n ->
  def job = j.getItem(n) ?: j.createProject(WorkflowJob, n)
  job.definition = new CpsFlowDefinition(new File("/tmp/jobs/\${n}.groovy").text.replaceAll("defaultValue: 'https://github.com/[^']*'", "defaultValue: '$GIT_URL'"), true); job.save()
}
def full = j.getItem('CICD-Complet') ?: j.createProject(WorkflowJob, 'CICD-Complet')
full.definition = new CpsScmFlowDefinition(new hudson.plugins.git.GitSCM(hudson.plugins.git.GitSCM.createRepoList('$GIT_URL', null), [new hudson.plugins.git.BranchSpec('*/main')], null, null, []), 'Jenkinsfile'); full.save()
j.save(); println 'Jenkins configured'
G
rm -rf /tmp/jobs; cp -r "$PROJET/jenkins" /tmp/jobs; chown -R jenkins /tmp/jobs /tmp/conf.groovy /tmp/kubeconfig
CJ=$(mktemp)
CRUMB=$(curl -fsS -c $CJ -u "admin:$JPASS" localhost:8080/crumbIssuer/api/json | sed 's/.*"crumb":"\([^"]*\)".*/\1/')
curl -fsS -b $CJ -u "admin:$JPASS" -H "Jenkins-Crumb: $CRUMB" --data-urlencode "script@/tmp/conf.groovy" localhost:8080/scriptText
rm -f $CJ /tmp/conf.groovy
