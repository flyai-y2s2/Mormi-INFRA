# Web/WAS VM 컨테이너 구성

Web/WAS VM에는 컨테이너 세 개가 `mormi-services` Docker 네트워크에서 실행된다. 이 문서는 [`../../envs/pilot`](../../envs/pilot)이 만든 VM 위에서 쓰는 설정을 다룬다.

| 컨테이너 | 이미지 | 포트 | 역할 |
| --- | --- | --- | --- |
| `mormi-nginx` | `nginx:1.29-alpine` + [`nginx.conf`](nginx.conf) | 호스트 80 | ALB 요청을 받아 Next.js로 전달하고, HTTP와 `www`를 `https://iamsam.kr`로 리다이렉트 |
| `mormi-web` | Mormi-FE `mormi-web/Dockerfile` | 3000(네트워크 내부) | Next.js. `/api/be/*`를 Spring Boot로 프록시 |
| `mormi-backend` | Mormi-BE `Dockerfile` | 8080(네트워크 내부) | Spring Boot. DB와 AI VM에 접속 |

호스트에 여는 포트는 Nginx의 80 하나다. Web ACG는 LB 서브넷에서 오는 80만 허용한다.

## Nginx 동작

| 요청 | 처리 |
| --- | --- |
| `X-Forwarded-Proto: https` | Next.js로 전달 |
| `X-Forwarded-Proto: http` | `https://iamsam.kr` + 원래 경로로 301 |
| Host `www.iamsam.kr` | `https://iamsam.kr` + 원래 경로로 301 |
| `/api/be/health` | 리다이렉트 없이 전달. ALB 헬스체크가 쓴다 |

리다이렉트는 ALB가 보내는 `X-Forwarded-Proto` 헤더를 기준으로 한다. 헤더가 없으면 리다이렉트하지 않는다. 첫 적용 후 ALB가 이 헤더를 보내는지 확인한다. 프록시 제한 시간은 65초로, Next.js BE 프록시(55초)보다 길고 ALB 유휴 타임아웃(70초)보다 짧다.

## `mormi-web` 이미지

Vercel 대신 Docker로 실행한다. `package.json`의 `build`/`start`는 vinext 실험 경로이므로 Dockerfile은 `build:vercel`(`next build --webpack`)과 `next start`를 쓴다. `.env*` 파일은 `.dockerignore`로 이미지에서 뺀다.

`NEXT_PUBLIC_*` 값은 브라우저 번들에 들어가므로 빌드할 때 `--build-arg`로 넣는다. 나머지는 실행할 때 넣는다.

```sh
docker build \
  --build-arg NEXT_PUBLIC_POSTHOG_PROJECT_TOKEN=... \
  --build-arg NEXT_PUBLIC_POSTHOG_HOST=... \
  -t mormi-registry.kr.ncr.ntruss.com/mormi-web:<git-sha> \
  mormi-web
```

## `mormi-web` 환경변수

Vercel 프로젝트에 있던 값은 Vercel 대시보드에서 확인해 옮긴다. 비밀값은 저장소나 이미지에 넣지 않는다.

| 이름 | 시점 | 비밀 | NCP 값 | 비고 |
| --- | --- | --- | --- | --- |
| `BACKEND_ORIGIN` | 실행 | 아니오 | `http://mormi-backend:8080` | 운영 모드는 `localhost`·`127.0.0.1`을 거부하므로 컨테이너 이름을 쓴다 |
| `NEXT_PUBLIC_POSTHOG_PROJECT_TOKEN` | **빌드** | 아니오 | Vercel 값 | 비우면 분석 비활성 |
| `NEXT_PUBLIC_POSTHOG_HOST` | **빌드** | 아니오 | Vercel 값 | |
| `MORMI_ENABLE_AI_TEST_PAGE` | 실행 | 아니오 | `false` | 아동 테스트 배포에서는 끈다 |
| `ENABLE_LOCAL_REPORT_ADMIN` | 실행 | 아니오 | Vercel 값 | 교사 리포트 프록시 사용 여부 |
| `LOCAL_REPORT_ADMIN_KEY` | 실행 | **예** | Vercel 값 | |
| `TEACHER_REPORT_PASSWORD` | 실행 | **예** | Vercel 값 | 12자 이상 |
| `TEACHER_REPORT_SESSION_SECRET` | 실행 | **예** | Vercel 값 | 32자 이상 |
| `LOCAL_REPORT_ADMIN_ALLOW_INSECURE_ORIGIN` | 실행 | 아니오 | 결정 필요 | 아래 참고 |
| `LOCAL_REPORT_ADMIN_ORIGIN` | 실행 | 아니오 | 비움 | 비우면 `BACKEND_ORIGIN`을 쓴다 |
| `MORMI_AI_BASE_URL`, `AI_ORIGIN` | 실행 | 아니오 | **넣지 않음** | `/api/mormi/*`는 임시 개발용이다. 운영 대화는 Spring BE를 거친다 |
| `MORMI_AI_SERVICE_KEY`, `MORMI_DIALOGUE_SERVICE_KEY` | 실행 | **예** | **넣지 않음** | 위와 같음 |
| `ANTHROPIC_API_KEY` | 실행 | **예** | **넣지 않음** | 예전 한 턴 대화 대체 경로용. 키는 AI 서버에만 둔다 |
| `MORMI_START_LOCAL_AI` | - | - | - | 로컬 스크립트 전용 |

교사 리포트 프록시는 운영 모드에서 `https` 백엔드만 허용한다. NCP에서는 `mormi-web`과 `mormi-backend`가 같은 VM의 Docker 네트워크에서 `http`로 통신하므로, 이 기능을 쓰려면 `LOCAL_REPORT_ADMIN_ALLOW_INSECURE_ORIGIN=true`가 필요하다. 이 경우 관리자 키와 리포트는 VM 밖으로 나가지 않는다. 사용 여부는 팀이 정한다.
