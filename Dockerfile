# ─────────────────────────────────────────────
# Stage 1: Build
# ─────────────────────────────────────────────
FROM maven:3.9.6-eclipse-temurin-17 AS builder

WORKDIR /build

# Cache dependency layer (only re-runs when pom.xml changes)
COPY pom.xml .
RUN mvn dependency:go-offline -B

# Copy source and build
COPY src ./src
RUN mvn clean package -DskipTests -B

# ─────────────────────────────────────────────
# Stage 2: Runtime (slim JRE image)
# ─────────────────────────────────────────────
FROM eclipse-temurin:17-jre-jammy

# Non-root user for security
RUN groupadd --system alpharide && useradd --system --gid alpharide alpharide

WORKDIR /app

# Copy JAR from builder
COPY --from=builder /build/target/alpharide-*.jar app.jar

# Create logs directory
RUN mkdir -p logs && chown -R alpharide:alpharide /app

USER alpharide

# JVM tuning for containerised environments
ENV JAVA_OPTS="-Xms512m -Xmx1g \
    -XX:+UseContainerSupport \
    -XX:MaxRAMPercentage=75.0 \
    -XX:+UseG1GC \
    -XX:G1HeapRegionSize=16m \
    -XX:+HeapDumpOnOutOfMemoryError \
    -XX:HeapDumpPath=/app/logs/heap.hprof \
    -Djava.security.egd=file:/dev/./urandom"

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 \
    CMD curl -f http://localhost:8080/api/actuator/health || exit 1

ENTRYPOINT ["sh", "-c", "java $JAVA_OPTS -jar app.jar"]
