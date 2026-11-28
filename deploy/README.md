# Pull 방식 배포

NCP 앱 VM은 Private 서브넷에 있어 GitHub Actions가 SSH로 들어갈 수 없다. 그래서 VM이 스스로 배포 요청을 가져가 실행한다.

```
GitHub Actions ─ 이미지 push ─> NCR (mormi-registry.kr.ncr.ntruss.com)
      │
      ├─ 요청 작성 ─> 배포 버킷 deploy/<service>.json
      └─ 결과 대기 <─ 배포 버킷 deploy/<service>.status.json
                                   ▲
VM의 mormi-deploy-agent (1분마다) ─┘ 요청 확인 → 이미지 pull → /deploy/ncp-deploy.sh 실행 → 결과 기록
```

VM은 NAT Gateway로 나가는 연결만 쓴다. 들어오는 포트를 열지 않고, GitHub에 SSH 키를 두지 않는다.

## 서비스

| 서비스 | VM | 비밀값 파일(버킷) | VM 위치 |
| --- | --- | --- | --- |
| `backend` | Web/WAS | `secrets/backend.env` | `/etc/mormi-backend/mormi.env` |
| `web` | Web/WAS | `secrets/web.env` | `/etc/mormi-web/mormi.env` |
| `ai` | AI | `secrets/ai.env` | `/etc/mormi-ai/mormi.env` |

## 요청과 결과

`deploy/<service>.json`

```json
{
  "request_id": "12345678-1",
  "image": "mormi-registry.kr.ncr.ntruss.com/mormi-backend:<git-sha>",
  "action": "deploy",
  "params": { "canary": "25" }
}
```

- `request_id`가 지난번과 다를 때만 한 번 실행한다. 실패해도 자동으로 다시 시도하지 않으므로, 다시 배포하려면 새 요청을 쓴다.
- `image`는 `REGISTRY`로 시작해야 한다. 다른 저장소의 이미지는 거부한다.
- `image`가 비어 있으면 그 서비스에서 마지막으로 성공한 이미지를 쓴다. AI 긴급 V2 차단처럼 빌드 없이 현재 버전에 동작을 요청할 때 쓴다. 성공한 적이 없으면 거부한다.
- `action`과 `params`는 배포 스크립트에 `DEPLOY_ACTION`, `DEPLOY_PARAM_<KEY>` 환경변수로 전달한다. 영문, 숫자, 일부 기호만 허용한다.

에이전트는 이미지 안의 `/deploy/ncp-deploy.sh`를 실행한다. 배포 절차는 앱 저장소가 이미지와 함께 관리한다. 스크립트가 받는 값은 `IMAGE_URI`, `REGISTRY`, `DEPLOY_ACTION`, `DEPLOY_REQUEST_ID`, `MORMI_ENV_FILE`, `DEPLOY_PARAM_*`이다. 모델처럼 큰 파일을 받을 수 있도록 VM 키(`NCP_ACCESS_KEY`, `NCP_SECRET_KEY`)와 `OBJECT_STORAGE_ENDPOINT`, `OBJECT_STORAGE_REGION`도 환경변수로 받는다. 제한 시간은 40분이다.

결과는 `deploy/<service>.status.json`에 `running`, `succeeded`, `failed`와 로그 마지막 40줄로 남는다. 전체 로그는 VM의 `/var/log/mormi-deploy/`에 있다.

## 설치

Terraform Init Script가 VM 생성 시 다음을 설치한다.

| 파일 | 내용 |
| --- | --- |
| `/usr/local/bin/mormi-deploy-agent` | [`agent/mormi-deploy-agent.sh`](agent/mormi-deploy-agent.sh) |
| `/etc/systemd/system/mormi-deploy-agent.{service,timer}` | 부팅 2분 뒤부터, 직전 실행이 끝나고 60초마다 실행 |
| `/etc/mormi-deploy/agent.env` | VM용 키, 버킷, NCR, 감시할 서비스. root만 읽기(600) |
| `/etc/mormi-nginx/default.conf` | Web VM만. [`web/nginx.conf`](web/nginx.conf) |

Init Script는 VM을 만들 때 한 번만 실행된다. 에이전트를 고쳐도 이미 있는 VM에는 반영되지 않으며, Terraform은 이 변경으로 VM을 다시 만들지 않는다.

## 준비할 키

| 용도 | 권한 | 보관 |
| --- | --- | --- |
| CI | NCR push, 배포 버킷 `deploy/*` 쓰기·읽기 | 각 앱 저장소 GitHub Secrets |
| VM 에이전트 | NCR pull, 배포 버킷 읽기, `deploy/*.status.json` 쓰기, 모델 버킷 읽기 | `terraform.tfvars`의 `deploy_agent_access_key`, `deploy_agent_secret_key` |

VM 키는 Init Script에 들어가므로 NCP 콘솔의 Init Script 화면과 Terraform state에서 보인다. 다른 권한이 없는 전용 Sub Account를 쓴다. 비밀값 파일은 콘솔에서 배포 버킷의 `secrets/`에 올린다.
