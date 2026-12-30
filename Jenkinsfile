// Full CI/CD chain: build, tests, quality, images, registry, Kubernetes
// REGISTRY = your Docker Hub user name, or the address of a local registry (then leave REGISTRY_CREDENTIALS empty)
pipeline {
    agent any
    tools {
        jdk 'JAVA_HOME'
        maven 'M2_HOME'
    }
    parameters {
        string(name: 'REGISTRY', defaultValue: '172.17.0.1:5000', description: 'Docker Hub user name, or local registry address')
        string(name: 'REGISTRY_CREDENTIALS', defaultValue: '', description: 'Jenkins credentials id for Docker Hub (dockerhub-credentials), empty for the local registry')
    }
    environment {
        IMAGE_TAG = "${BUILD_NUMBER}"
        // On the first run of a job, parameters are not yet visible to "sh": pass the value explicitly
        REGISTRY = "${params.REGISTRY}"
    }
    stages {
        stage('Checkout') {
            steps { checkout scm }
        }
        stage('Build & Tests backend') {
            steps { dir('backend') { sh 'mvn -B -ntp clean package' } }
            post { always { junit 'backend/target/surefire-reports/*.xml' } }
        }
        stage('SonarQube') {
            steps {
                withSonarQubeEnv('SonarQube') {
                    dir('backend') { sh 'mvn -B -ntp sonar:sonar' }
                }
            }
        }
        stage('Quality Gate') {
            steps {
                timeout(time: 10, unit: 'MINUTES') { waitForQualityGate abortPipeline: true }
            }
        }
        stage('Docker images') {
            steps {
                sh 'docker build -t $REGISTRY/backend:$IMAGE_TAG backend'
                sh 'docker build -t $REGISTRY/frontend:$IMAGE_TAG frontend'
            }
        }
        stage('Push images') {
            steps {
                script {
                    def push = { sh 'docker push $REGISTRY/backend:$IMAGE_TAG && docker push $REGISTRY/frontend:$IMAGE_TAG' }
                    if (params.REGISTRY_CREDENTIALS) {
                        withCredentials([usernamePassword(credentialsId: params.REGISTRY_CREDENTIALS, usernameVariable: 'DOCKER_USER', passwordVariable: 'DOCKER_PASS')]) {
                            sh 'echo "$DOCKER_PASS" | docker login -u "$DOCKER_USER" --password-stdin'
                            push()
                        }
                    } else {
                        push()
                    }
                }
            }
            post { always { sh 'docker logout || true' } }
        }
        stage('Deploy to Kubernetes') {
            steps {
                withCredentials([file(credentialsId: 'kubeconfig', variable: 'KUBECONFIG')]) {
                    sh '''
                        kubectl apply -f k8s/00-namespace.yaml
                        for f in spring-deployment mysql-deployment frontend-deployment; do
                            sed -e "s#DOCKERHUB_USER/backend:1.0#$REGISTRY/backend:$IMAGE_TAG#" \
                                -e "s#DOCKERHUB_USER/frontend:1.0#$REGISTRY/frontend:$IMAGE_TAG#" k8s/$f.yaml | kubectl apply -f -
                        done
                        kubectl -n devops rollout status deployment/mysql    --timeout=300s
                        kubectl -n devops rollout status deployment/spring   --timeout=300s
                        kubectl -n devops rollout status deployment/frontend --timeout=300s
                        kubectl -n devops get pods,svc
                    '''
                }
            }
        }
    }
}
