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
        ffmpeg python3 python3-pip ca-certificates \
    && pip3 install --no-cache-dir piper-tts==1.9.2 pillow==12.3.0 \
    && rm -rf /var/lib/apt/lists/*
# The daily video report (Tools/daily-report): renderer, fonts, Yoshi, and
# the narration voice, checked by rendering the test fixtures so a broken
# renderer fails the build rather than the noon report.
COPY Tools ./Tools
RUN python3 Tools/daily-report/fetch_voice.py Tools/daily-report/voices \
    && python3 Tools/daily-report/check.py --voice Tools/daily-report/voices/en_US-lessac-medium.onnx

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
