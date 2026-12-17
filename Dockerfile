# syntax=docker/dockerfile:1.6
#
# Kiln core (kiln_cms/, pinned submodule) plus the Verscienta News overlay.
# This mirrors kiln_cms/Dockerfile at the pinned tag (v1.16.1) with paths moved
# under kiln_cms/; re-sync it, and these ARGs, on every Kiln bump. The ARGs
# must match .tool-versions.
ARG ELIXIR_VERSION=1.20.4
ARG OTP_VERSION=29.1.1
ARG DEBIAN_VERSION=trixie-20261005-slim
ARG NODE_VERSION=22.23.5
ARG RUNNER_DEBIAN_VERSION=trixie-20261020-slim

FROM node:${NODE_VERSION}-trixie-slim AS node

# rclone for Kiln's offsite backups, pinned by checksum (see kiln_cms/Dockerfile).
FROM debian:${RUNNER_DEBIAN_VERSION} AS rclone
ARG TARGETARCH
ARG KILN_RCLONE_VERSION=1.76.0
ARG KILN_RCLONE_SHA256_AMD64=b00f00b3266c3764413afe599d3ec316f6f43b3e0ea8a0bc1d186d2133e46df7
ARG KILN_RCLONE_SHA256_ARM64=ee169016675e23a69d77240565133ff7dbc9b33d16fa8f7053d4af39f1eaeb78
RUN set -eu; \
  arch="${TARGETARCH:-$(dpkg --print-architecture)}"; \
  case "$arch" in \
    amd64) sha="$KILN_RCLONE_SHA256_AMD64" ;; \
    arm64) sha="$KILN_RCLONE_SHA256_ARM64" ;; \
    *) echo "no pinned rclone for architecture $arch" >&2; exit 1 ;; \
  esac; \
  apt-get update -y \
  && apt-get install -y --no-install-recommends ca-certificates curl unzip \
  && curl -fsSLo /tmp/rclone.zip \
     "https://downloads.rclone.org/v${KILN_RCLONE_VERSION}/rclone-v${KILN_RCLONE_VERSION}-linux-${arch}.zip" \
  && echo "${sha}  /tmp/rclone.zip" | sha256sum -c - \
  && unzip -j /tmp/rclone.zip "rclone-v${KILN_RCLONE_VERSION}-linux-${arch}/rclone" -d /usr/local/bin \
  && chmod 0755 /usr/local/bin/rclone \
  && /usr/local/bin/rclone version

FROM hexpm/elixir:${ELIXIR_VERSION}-erlang-${OTP_VERSION}-debian-${DEBIAN_VERSION} AS builder
RUN apt-get update -y \
  && apt-get install -y build-essential git libvips-dev \
  && apt-get clean && rm -f /var/lib/apt/lists/*_*
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
  && node --version && npm --version

WORKDIR /app
COPY kiln_cms/rel/docker/httpc_header_limit.escript /opt/httpc_header_limit.escript
RUN set -eu; \
  beam="$(erl -noshell -eval 'io:format("~s", [code:which(httpc)]), halt().')"; \
  mkdir -p /opt/httpc-stock && cp "$beam" /opt/httpc-stock/httpc.beam; \
  escript /opt/httpc_header_limit.escript
COPY kiln_cms/rel/docker/retry_download.sh /opt/retry_download.sh
RUN mix local.hex --force && mix local.rebar --force
ENV MIX_ENV="prod"
ARG KILN_ML=""
ENV KILN_ML=${KILN_ML}

# Dependencies: the core's, plus the overlay's dependency plugins when
# config/project_deps.exs and config/project.lock exist (Kiln 1.4+, #1967).
COPY kiln_cms/mix.exs kiln_cms/mix.lock ./
# One COPY: a glob that matches nothing is only allowed beside real sources.
COPY kiln_cms/config/ml_flag.exs kiln_cms/config/strict_test_flag.exs kiln_cms/config/project_deps_hook.exs \
  config/project_dep[s].exs config/project.loc[k] config/
COPY kiln_cms/sdk/kiln_plugin sdk/kiln_plugin
RUN mix deps.get --only $MIX_ENV
COPY kiln_cms/config/config.exs kiln_cms/config/prod.exs config/
ARG KILN_FETCH_ATTEMPTS
ARG KILN_FETCH_BACKOFF
RUN if [ -d deps/bumblebee ]; then \
  ERL_FLAGS="+S 2:2" sh /opt/retry_download.sh mix deps.compile \
  complex nx nx_image nx_signal polaris axon safetensors unpickler \
  rustler_precompiled unzip tokenizers bumblebee; \
  fi
RUN ERL_FLAGS="+S 2:2" \
  ERL_COMPILER_OPTIONS='[nowarn_deprecated_catch,nowarn_export_var_subexpr,{nowarn_deprecated_function,[{lists,zf,2}]}]' \
  sh /opt/retry_download.sh mix deps.compile
RUN sh /opt/retry_download.sh mix tailwind.install --if-missing \
  && sh /opt/retry_download.sh mix esbuild.install --if-missing

COPY kiln_cms/priv priv
COPY kiln_cms/lib lib
COPY kiln_cms/projects projects
COPY kiln_cms/assets assets
# The overlay compiles inside the core, under projects/, and activates via
# config/project.exs.
COPY projects/verscienta_news projects/verscienta_news
COPY config/project.exs config/project.exs
RUN if [ -d projects/verscienta_news/priv ]; then cp -R projects/verscienta_news/priv/. priv/; fi
RUN npm --prefix assets ci --no-update-notifier --no-fund
RUN ERL_FLAGS="+S 2:2" mix compile --long-compilation-threshold 600
RUN mix assets.deploy

COPY kiln_cms/config/runtime.exs config/
COPY kiln_cms/config/runtime config/runtime
COPY kiln_cms/rel rel
RUN mix sentry.package_source_code
RUN set -eu; \
  beam="$(erl -noshell -eval 'io:format("~s", [code:which(httpc)]), halt().')"; \
  cp /opt/httpc-stock/httpc.beam "$beam"; \
  rm -rf /opt/httpc-stock /opt/httpc_header_limit.escript /opt/retry_download.sh
RUN mix release
RUN elixir -e ' \
  app = \
    Path.wildcard("_build/prod/rel/kiln_cms/lib/kiln_cms-*/ebin/kiln_cms.app") \
    |> List.first() || raise("release .app not found"); \
  {:ok, [{:application, :kiln_cms, props}]} = :file.consult(String.to_charlist(app)); \
  mods = Keyword.get(props, :modules, []); \
  for m <- [KilnCMSWeb.AshJsonApiRouter, KilnCMSWeb.GraphqlSchema], m not in mods do \
    raise("#{inspect(m)} missing from release .app :modules — the release would 500 on its API surface") \
  end; \
  IO.puts("release wiring verified: API routers present in .app :modules")'

# Newer than Kiln's old bookworm runner on purpose: PDF metadata stripping
# needs qpdf 11.10+ (see kiln_cms/Dockerfile, #807).
FROM debian:${RUNNER_DEBIAN_VERSION} AS runner
RUN apt-get update -y \
  && apt-get upgrade -y --no-install-recommends \
  && apt-get install -y --no-install-recommends \
     libstdc++6 openssl libncurses6 locales ca-certificates libvips42t64 curl gnupg qpdf \
  && apt-get clean && rm -f /var/lib/apt/lists/*_*
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
RUN curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc \
     | gpg --dearmor -o /usr/share/keyrings/postgresql.gpg \
  && echo "deb [signed-by=/usr/share/keyrings/postgresql.gpg] https://apt.postgresql.org/pub/repos/apt trixie-pgdg main" \
     > /etc/apt/sources.list.d/pgdg.list \
  && apt-get update -y \
  && apt-get install -y --no-install-recommends postgresql-client-18 \
  && apt-get purge -y gnupg && apt-get autoremove -y \
  && apt-get clean && rm -f /var/lib/apt/lists/*_*
SHELL ["/bin/sh", "-c"]
COPY --from=rclone /usr/local/bin/rclone /usr/local/bin/rclone
RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen
ENV LANG=en_US.UTF-8 LANGUAGE=en_US:en LC_ALL=en_US.UTF-8
ENV VIPS_BLOCK_UNTRUSTED=1

WORKDIR /app
RUN mkdir -p /var/backups/kiln /app/media && chown nobody /app /var/backups/kiln /app/media
ENV MIX_ENV="prod"
COPY --from=builder --chown=nobody:root /app/_build/${MIX_ENV}/rel/kiln_cms ./
# Fails the build if the runtime cannot do post-quantum key exchange.
RUN set -eu; \
  boot="$(ls /app/releases/*/start_clean.boot)"; \
  /app/erts-*/bin/erl -noshell -boot "${boot%.boot}" -boot_var RELEASE_LIB /app/lib \
    -pa /app/lib/*/ebin -eval ' \
      Kems = proplists:get_value(kems, crypto:supports(), []), \
      Tls = lists:member(x25519mlkem768, ssl:groups(default)), \
      Ssh = lists:member('"'"'mlkem768x25519-sha256'"'"', \
                         proplists:get_value(kex, ssh:default_algorithms(), [])), \
      [{_, _, OpenSSL} | _] = crypto:info_lib(), \
      case {lists:member(mlkem768, Kems), Tls, Ssh} of \
        {true, true, true} -> \
          io:format("post-quantum key exchange verified on ~s~n", [OpenSSL]), halt(0); \
        Missing -> \
          io:format(standard_error, \
            "post-quantum key exchange missing on ~s: {ml_kem, hybrid_tls, hybrid_ssh} = ~p~n", \
            [OpenSSL, Missing]), \
          halt(1) \
      end.'
ARG GIT_SHA=""
ARG SOURCE_COMMIT=""
ARG BUILD_DATE=""
ENV KILN_GIT_SHA=${GIT_SHA:-${SOURCE_COMMIT}}
ENV KILN_BUILD_DATE=${BUILD_DATE}
USER nobody
ENV PHX_SERVER=true PORT=4000
EXPOSE 4000
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
  CMD curl -fsS "http://127.0.0.1:${PORT:-4000}/live" || exit 1
CMD ["/bin/sh", "-c", "/app/bin/migrate && /app/bin/server"]
