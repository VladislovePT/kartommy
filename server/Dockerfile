FROM dart:3.14 AS build
WORKDIR /app
COPY pubspec.yaml pubspec.lock ./
COPY recording recording
RUN dart pub get
COPY bin bin
COPY lib lib
RUN dart compile exe bin/server.dart -o server && mkdir /empty

FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /app/server /server
COPY tracks /tracks
# Owned by the user below, so that a new volume can be written to.
COPY --from=build --chown=1000:1000 /empty /data
ARG VERSION=
ENV VERSION=$VERSION
USER 1000:1000
VOLUME /data
EXPOSE 8080
ENTRYPOINT ["/server"]
