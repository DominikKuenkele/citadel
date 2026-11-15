# musl links it statically, so it doesn't depend on the device's own libraries, which firmware
# updates change.
FROM ghcr.io/rust-cross/rust-musl-cross:armv7-musleabihf@sha256:dd494898259cf6981f9832bfd4437ddfc8393605164b3c242e4efe8a6bc30dfb AS build
WORKDIR /src
COPY Cargo.toml Cargo.lock ./
COPY src src
RUN cargo test --locked --quiet --target "$(rustc -vV | sed -n "s/^host: //p")" && cargo build --release --locked --target armv7-unknown-linux-musleabihf

FROM scratch
COPY --from=build /src/target/armv7-unknown-linux-musleabihf/release/citadel-remarkable /
