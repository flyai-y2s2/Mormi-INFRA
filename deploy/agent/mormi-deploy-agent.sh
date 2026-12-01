#!/bin/bash
# Pull-based deploy agent for Mormi pilot VMs. mormi-deploy-agent.timer runs it every minute.
#
# For each service on this VM it reads deploy/<service>.json from the deploy bucket. A new
# request_id makes it fetch secrets/<service>.env, pull the image from NCR, run the image's
# /deploy/ncp-deploy.sh, and write deploy/<service>.status.json. Each request runs once.
# A request without an image (for example an emergency action) uses the last image that
# succeeded for that service.
set -euo pipefail

CONFIG_FILE="${MORMI_DEPLOY_CONFIG:-/etc/mormi-deploy/agent.env}"
STATE_DIR="${MORMI_DEPLOY_STATE_DIR:-/var/lib/mormi-deploy}"
LOG_DIR="${MORMI_DEPLOY_LOG_DIR:-/var/log/mormi-deploy}"
ENV_ROOT="${MORMI_DEPLOY_ENV_ROOT:-/etc}"
DEPLOY_TIMEOUT="${MORMI_DEPLOY_TIMEOUT:-40m}"
LOG_TAIL_LINES=40

# shellcheck source=/dev/null
. "${CONFIG_FILE}"
: "${NCP_ACCESS_KEY:?}" "${NCP_SECRET_KEY:?}" "${DEPLOY_BUCKET:?}" "${REGISTRY:?}" "${SERVICES:?}"
OBJECT_STORAGE_ENDPOINT="${OBJECT_STORAGE_ENDPOINT:-https://kr.object.ncloudstorage.com}"
OBJECT_STORAGE_REGION="${OBJECT_STORAGE_REGION:-kr-standard}"

umask 077
mkdir -p "${STATE_DIR}" "${LOG_DIR}"

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }
now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

# Keys go to curl through stdin so they never appear in the process list.
# s3 GET <key> <output-file> downloads; s3 PUT <key> <input-file> uploads. Prints the HTTP code.
s3() {
  local method="$1" key="$2" file="$3"
  local args=(-sS --max-time 60 -w '%{http_code}' -X "${method}"
    --aws-sigv4 "aws:amz:${OBJECT_STORAGE_REGION}:s3")
  if [ "${method}" = GET ]; then
    args+=(-o "${file}")
  else
    args+=(-o /dev/null -H 'Content-Type: application/json' --data-binary "@${file}")
  fi
  printf 'user = "%s:%s"\n' "${NCP_ACCESS_KEY}" "${NCP_SECRET_KEY}" \
    | curl -K - "${args[@]}" "${OBJECT_STORAGE_ENDPOINT}/${DEPLOY_BUCKET}/${key}" \
    || true
}

write_status() {
  local service="$1" request_id="$2" image="$3" action="$4" state="$5" started="$6" log_file="${7:-}"
  local status_file finished="" tail_json="[]"
  status_file="$(mktemp)"
  if [ "${state}" != running ]; then finished="$(now)"; fi
  if [ -n "${log_file}" ] && [ -f "${log_file}" ]; then
    tail_json="$(tail -n "${LOG_TAIL_LINES}" "${log_file}" | jq -R . | jq -s .)"
  fi
  jq -n \
    --arg request_id "${request_id}" --arg service "${service}" --arg image "${image}" \
    --arg action "${action}" --arg state "${state}" --arg host "$(hostname)" \
    --arg started_at "${started}" --arg finished_at "${finished}" --argjson log_tail "${tail_json}" \
    '{request_id: $request_id, service: $service, image: $image, action: $action, state: $state,
      host: $host, started_at: $started_at, finished_at: $finished_at, log_tail: $log_tail}' \
    > "${status_file}"
  local code
  code="$(s3 PUT "deploy/${service}.status.json" "${status_file}")"
  rm -f "${status_file}"
  if [ "${code}" != 200 ]; then log "${service}: status upload failed with HTTP ${code}"; fi
}

process_service() {
  local service="$1"
  local request_file code
  request_file="$(mktemp)"
  code="$(s3 GET "deploy/${service}.json" "${request_file}")"
  if [ "${code}" = 404 ]; then rm -f "${request_file}"; return 0; fi
  if [ "${code}" != 200 ]; then log "${service}: request fetch failed with HTTP ${code}"; rm -f "${request_file}"; return 1; fi

  local request_id image action
  request_id="$(jq -r '.request_id // ""' "${request_file}")"
  image="$(jq -r '.image // ""' "${request_file}")"
  action="$(jq -r '.action // "deploy"' "${request_file}")"

  local applied=""
  applied="$(cat "${STATE_DIR}/${service}.applied" 2>/dev/null || true)"
  if [ -z "${request_id}" ] || [ "${request_id}" = "${applied}" ]; then rm -f "${request_file}"; return 0; fi
  if [ -z "${image}" ]; then
    image="$(cat "${STATE_DIR}/${service}.image" 2>/dev/null || true)"
  fi

  local started log_file
  started="$(now)"
  log_file="${LOG_DIR}/${service}-${request_id//[^A-Za-z0-9._-]/_}.log"
  : > "${log_file}"

  # Only run images from our registry with safe identifiers and action names.
  local reject=""
  [[ "${request_id}" =~ ^[A-Za-z0-9._-]{1,100}$ ]] || reject="invalid request_id"
  if [ -z "${image}" ]; then
    reject="no image in the request and no earlier successful image"
  elif [[ "${image}" != "${REGISTRY}/"* || ! "${image}" =~ ^[A-Za-z0-9./:_@-]+$ ]]; then
    reject="image must come from ${REGISTRY}"
  fi
  [[ "${action}" =~ ^[a-z0-9-]{1,40}$ ]] || reject="invalid action"
  local params=()
  if [ -z "${reject}" ]; then
    while IFS=$'\t' read -r key value; do
      [ -n "${key}" ] || continue
      if [[ ! "${key}" =~ ^[A-Za-z0-9_]{1,40}$ ]] || [[ ! "${value}" =~ ^[A-Za-z0-9._:/-]{0,200}$ ]]; then
        reject="invalid param ${key}"; break
      fi
      params+=("DEPLOY_PARAM_${key^^}=${value}")
    done < <(jq -r '(.params // {}) | to_entries[] | [.key, (.value | tostring)] | @tsv' "${request_file}")
  fi
  rm -f "${request_file}"

  log "${service}: request ${request_id} action=${action} image=${image}"
  write_status "${service}" "${request_id}" "${image}" "${action}" running "${started}"

  local state=failed
  if [ -n "${reject}" ]; then
    echo "rejected: ${reject}" >> "${log_file}"
  elif run_request "${service}" "${request_id}" "${image}" "${action}" "${log_file}" "${params[@]}"; then
    state=succeeded
    printf '%s\n' "${image}" > "${STATE_DIR}/${service}.image"
  fi

  printf '%s\n' "${request_id}" > "${STATE_DIR}/${service}.applied.tmp"
  mv "${STATE_DIR}/${service}.applied.tmp" "${STATE_DIR}/${service}.applied"
  write_status "${service}" "${request_id}" "${image}" "${action}" "${state}" "${started}" "${log_file}"
  log "${service}: request ${request_id} ${state}"
}

run_request() {
  # Called as an if-condition, where set -e is off, so every step checks its own result.
  local service="$1" request_id="$2" image="$3" action="$4" log_file="$5"
  shift 5
  local env_dir="${ENV_ROOT}/mormi-${service}" env_tmp script code
  {
    mkdir -p "${env_dir}" || return 1
    env_tmp="$(mktemp "${env_dir}/.mormi.env.XXXXXX")" || return 1
    code="$(s3 GET "secrets/${service}.env" "${env_tmp}")"
    if [ "${code}" != 200 ]; then
      rm -f "${env_tmp}"
      echo "secrets/${service}.env fetch failed with HTTP ${code}"
      return 1
    fi
    chmod 600 "${env_tmp}" && mv "${env_tmp}" "${env_dir}/mormi.env" || return 1

    local login_output pulled=0
    if ! login_output="$(printf '%s' "${NCP_SECRET_KEY}" \
      | docker login --username "${NCP_ACCESS_KEY}" --password-stdin "${REGISTRY}" 2>&1)"; then
      echo "registry login failed: ${login_output##*$'\n'}"
      return 1
    fi
    docker pull --quiet "${image}" >/dev/null && pulled=1
    # Do not leave registry credentials in the Docker config between runs.
    docker logout "${REGISTRY}" >/dev/null 2>&1 || true
    [ "${pulled}" -eq 1 ] || { echo "image pull failed"; return 1; }

    script="$(mktemp)" || return 1
    if ! docker run --rm --entrypoint cat "${image}" /deploy/ncp-deploy.sh > "${script}"; then
      rm -f "${script}"
      echo "image has no /deploy/ncp-deploy.sh"
      return 1
    fi

    local rc=0
    # Object Storage credentials let a deploy script fetch large assets such as model files.
    # Export them instead of passing them as arguments so they stay out of the process list.
    export NCP_ACCESS_KEY NCP_SECRET_KEY OBJECT_STORAGE_ENDPOINT OBJECT_STORAGE_REGION
    timeout "${DEPLOY_TIMEOUT}" env \
      IMAGE_URI="${image}" REGISTRY="${REGISTRY}" DEPLOY_ACTION="${action}" \
      DEPLOY_REQUEST_ID="${request_id}" MORMI_ENV_FILE="${env_dir}/mormi.env" "$@" \
      bash "${script}" || rc=$?
    rm -f "${script}"
    [ "${rc}" -eq 0 ] || echo "deploy script exited with ${rc}"
    return "${rc}"
  } >> "${log_file}" 2>&1
}

rc=0
for service in ${SERVICES}; do
  [[ "${service}" =~ ^[a-z0-9-]+$ ]] || { log "skipping invalid service name"; continue; }
  process_service "${service}" || rc=1
done
exit "${rc}"
