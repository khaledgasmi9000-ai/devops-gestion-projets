# The jar is built before by Maven (mvn clean package), as in the Jenkins pipeline
FROM eclipse-temurin:21-jre
COPY target/*.jar app.jar
EXPOSE 8080
ENTRYPOINT ["java","-jar","/app.jar"]
