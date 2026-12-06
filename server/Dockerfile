FROM swift:6.0-jammy AS build
WORKDIR /build

COPY Package.swift ./
RUN swift package resolve

COPY Sources ./Sources
COPY Tests ./Tests
RUN swift build -c release --product App

FROM swift:6.0-jammy-slim
WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends imagemagick libheif1 \
    && rm -rf /var/lib/apt/lists/*

COPY --from=build /build/.build/release/App ./App
COPY Public ./Public
COPY Resources ./Resources

RUN mkdir -p /app/Data

ENV DATA_DIR=/app/Data
# The commit date of this build, for the home page's "Site last updated"
# (passed in by .github/workflows/deploy-server.yml; see SiteUpdated.swift).
ARG SITE_UPDATED_AT=""
ENV SITE_UPDATED_AT=$SITE_UPDATED_AT
EXPOSE 8080

ENTRYPOINT ["./App"]
