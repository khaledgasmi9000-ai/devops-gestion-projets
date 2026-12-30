// Session 2 - first pipeline: get the code, build it, test it, keep the jar
pipeline {
    agent any
    tools {
        jdk 'JAVA_HOME'
        maven 'M2_HOME'
    }
    parameters {
        string(name: 'GIT_URL', defaultValue: 'https://github.com/Alaa-Rami/DevOps-AppGestionDesProjets.git', description: 'Git repository')
        string(name: 'GIT_BRANCH_NAME', defaultValue: 'main', description: 'Branch')
    }
    stages {
        stage('GIT') {
            steps { git branch: params.GIT_BRANCH_NAME, url: params.GIT_URL }
        }
        stage('Build') {
            steps { dir('backend') { sh 'mvn -B -ntp clean compile' } }
        }
        stage('Tests') {
            steps { dir('backend') { sh 'mvn -B -ntp test' } }
            post { always { junit 'backend/target/surefire-reports/*.xml' } }
        }
        stage('Package') {
            steps { dir('backend') { sh 'mvn -B -ntp package -DskipTests' } }
            post { success { archiveArtifacts artifacts: 'backend/target/*.jar', fingerprint: true } }
        }
    }
}
