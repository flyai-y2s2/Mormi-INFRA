# 모르미 NCP 이관 검증 및 제한 파일럿

`envs/pilot`에는 파일럿 VPC, 서브넷 다섯 개, Private App의 인터넷 경로, VM용 ACG, Web/WAS VM과 AI VM, Cloud DB for PostgreSQL, 모델 버킷, Application Load Balancer를 정의한다. 아래 주소와 `KR-1`은 구축 후보이며 모의 계획에는 이 값을 사용한다. 실제 적용 전에 연결할 AWS VPC, 기존 NCP VPC, VPN의 주소 범위와 겹치지 않는지 확인하고 파일럿에 사용할 존을 확정한다. 현재 설정의 state backend는 로컬이며 운영 환경은 별도 state를 사용한다.

## 목표 아키텍처

VPC 이름은 `mormi-pilot-vpc`, 예제 VPC 대역은 `10.42.0.0/16`이다.

| 서브넷 이름 | 유형 / 용도 | 예제 CIDR | 배치 |
| --- | --- | --- | --- |
| `mormi-pilot-lb-subnet` | Public / LB 전용 | `10.42.0.0/24` | Application Load Balancer |
| `mormi-pilot-nat-subnet` | Public / NAT 전용 | `10.42.1.0/24` | NAT Gateway |
| `mormi-pilot-app-subnet` | Private / 일반 | `10.42.2.0/24` | Web/WAS VM(Nginx, Next.js, Spring Boot), AI VM(FastAPI Docker, LLM API 클라이언트) |
| `mormi-pilot-db-subnet` | Private / 일반 | `10.42.3.0/24` | PostgreSQL 1대 |
| `mormi-pilot-management-subnet` | Public / 일반 | `10.42.4.0/24` | 임시 Bastion |

- 사용자는 `https://iamsam.kr`로 접속한다. 요청은 Application Load Balancer를 거쳐 Web/WAS VM의 Nginx로 들어가고, Nginx는 모두 Next.js로 보낸다. Next.js 서버가 `/api/be/*`는 같은 VM의 Spring Boot로, `/api/mormi/*`는 AI VM으로 전달한다. 브라우저는 BE와 AI에 직접 접속하지 않는다. Web/WAS VM의 컨테이너 구성, Nginx 설정, Next.js 환경변수는 [`deploy/web`](deploy/web/README.md)에 정리한다.
- Web/WAS는 VPC 내부에서 AI VM을 호출하고, PostgreSQL에 TCP 5432로 접속한다. AI도 현재 `MORMI_DATABASE_URL`을 사용하므로 배포할 설정의 DB 접속 경로를 ACG 설계에 반영한다.
- Private App 서브넷의 인터넷 아웃바운드는 Public NAT Gateway로 라우팅한다. 예를 들어 AI의 외부 LLM API 호출이 이 경로를 사용한다. [NCP VPC 라우팅 설명](https://guide.ncloud-docs.com/docs/en/vpc-procedure-vpc)
- 관리자가 SSH를 쓸 때만 Bastion과 그 공인 IP를 생성한다. Bastion은 관리자 공인 IP에서, 앱 VM은 Bastion에서 오는 SSH만 허용한다. 앱 VM 초기 설정은 Init Script로 반복할 수 있게 작성한다.

### Private App 인터넷 경로

| Terraform 리소스 | 설계값 |
| --- | --- |
| `ncloud_nat_gateway.pilot` | Public NAT 서브넷에 공인 NAT Gateway 1개 |
| `ncloud_route_table.app` | 파일럿 VPC에 Private App 전용 사설 라우팅 테이블 1개 |
| `ncloud_route.app_internet` | 해당 테이블의 기본 IPv4 경로 `0.0.0.0/0`을 NAT Gateway로 지정 |
| `ncloud_route_table_association.app` | 이 라우팅 테이블을 Private App 서브넷에 연결 |

사설 라우팅 테이블에 자동 생성되는 LOCAL 경로로 VPC 내부 통신을 유지한다. Private DB 서브넷은 이 새 테이블에 연결하지 않는다. [NCP Route Table](https://guide.ncloud-docs.com/docs/networking-vpc-vpcdetailedroutetable)

### VM ACG

VM 역할별 ACG 세 개와 각 ACG의 규칙 리소스 하나씩을 만든다. 규칙 리소스는 ACG의 규칙 전체를 덮어쓰므로 ACG마다 하나만 두고, 아웃바운드도 명시한다. [NCP Provider ACG Rule](https://github.com/NaverCloudPlatform/terraform-provider-ncloud/blob/v4.0.7/docs/resources/access_control_group_rule.md)

| ACG | 인바운드 허용 | 아웃바운드 |
| --- | --- | --- |
| `mormi-pilot-web-acg` | LB 서브넷 → TCP `web_port`(기본 80), Bastion ACG → TCP 22 | 전체 허용 |
| `mormi-pilot-ai-acg` | Web ACG → TCP `ai_port`(기본 8000), Bastion ACG → TCP 22 | 전체 허용 |
| `mormi-pilot-bastion-acg` | `admin_cidrs` → TCP 22 | 전체 허용 |

`admin_cidrs`의 기본값은 빈 목록이라 Bastion SSH가 닫혀 있다. 접속이 필요할 때만 현재 공인 IP를 `/32`로 넣고 적용하며, 작업이 끝나면 다시 비운다. ALB에는 ACG가 없다. Cloud DB for PostgreSQL의 ACG는 아래 DB 절에서 다룬다. [NCP Provider PostgreSQL](https://github.com/NaverCloudPlatform/terraform-provider-ncloud/blob/v4.0.7/docs/resources/postgresql.md)

### 앱 VM

| Terraform 리소스 | 설계값 |
| --- | --- |
| `ncloud_login_key.pilot` | 파일럿 VM 공용 로그인 키 `mormi-pilot-key` |
| `ncloud_init_script.app` | VM 역할별 Init Script. 공통 [`scripts/bootstrap.sh`](envs/pilot/scripts/bootstrap.sh)를 실행하고 [배포 에이전트](deploy/README.md)를 설치한다. Web VM에는 Nginx 설정도 둔다 |
| `ncloud_network_interface.web` | Private App 서브넷의 NIC, Web ACG만 적용 |
| `ncloud_server.web` | Private App 서브넷의 `mormi-pilot-web`, 위 NIC를 기본 인터페이스로 사용 |
| `ncloud_network_interface.ai` | Private App 서브넷의 NIC, AI ACG만 적용 |
| `ncloud_server.ai` | Private App 서브넷의 `mormi-pilot-ai`, 위 NIC를 기본 인터페이스로 사용 |

Ladder Worker의 CPU 사용이 BE 응답 지연에 영향을 주지 않도록 AWS 운영 구조처럼 Web/WAS와 AI를 다른 VM에 둔다. 두 VM 모두 공인 IP는 붙이지 않는다. 사용자 요청은 ALB로 들어오고, 외부로 나가는 통신은 NAT Gateway를 쓴다. 서버 이미지 번호와 사양 코드는 `server_image_number`, `web_server_spec_code`, `ai_server_spec_code` 변수로 받는다. 값은 NCP Provider의 `ncloud_server_image_numbers`, `ncloud_server_specs` 데이터 소스로 조회한다. [NCP Provider Server](https://github.com/NaverCloudPlatform/terraform-provider-ncloud/blob/v4.0.7/docs/resources/server.md)

Init Script는 서버를 생성할 때 root 권한으로 한 번만 실행된다. 타임존을 `Asia/Seoul`로 바꾸고, Docker 로그 로테이션(`max-size=10m`, `max-file=5`)을 설정한 뒤 Docker 공식 apt 저장소에서 Docker Engine과 Compose 플러그인을 설치하고 `/opt/mormi/models`를 만든다. 앱 컨테이너는 Init Script가 아니라 배포 에이전트가 배포 요청을 받아 실행한다. Init Script는 서버를 만들 때만 실행되므로 앱 VM은 `init_script_no` 변경을 무시한다. 스크립트를 바꾸면 새 서버에서 확인한다. 진행 로그는 서버의 `/var/log/ncloud-init.log`에 남는다. [NCP Init Script](https://guide.ncloud-docs.com/docs/compute-server-init)

`ncloud_login_key`가 만든 개인 키는 Terraform state의 `private_key`에 평문으로 남는다. state 파일을 저장소나 공유 위치에 올리지 않는다. [NCP Provider Login Key](https://github.com/NaverCloudPlatform/terraform-provider-ncloud/blob/v4.0.7/docs/resources/login_key.md)

### Cloud DB for PostgreSQL

| Terraform 리소스 | 설계값 |
| --- | --- |
| `ncloud_postgresql.pilot` | Private DB 서브넷의 PostgreSQL 16 단일 서버. HA 없음, Rocky 8.10 이미지의 저장 암호화 옵션 미지원 |
| `ncloud_postgresql_users.app` | BE용 `mormi_be`, AI용 `mormi_ai` 사용자. Private App 서브넷에서만 접속 |
| `ncloud_postgresql_databases.app` | `mormi_be`, `mormi_ai` 데이터베이스. 각 서비스 사용자가 소유 |
| `ncloud_access_control_group_rule.db` | Cloud DB가 자동으로 만든 ACG에 Web ACG와 AI ACG의 TCP 5432만 허용 |
| `random_password.db` | 관리자, BE, AI 사용자 비밀번호 |

BE와 AI는 지금처럼 같은 서버의 서로 다른 데이터베이스를 쓴다. 서비스별 사용자를 두어 한쪽 비밀번호가 노출되어도 다른 서비스의 데이터를 바로 쓰지 못하게 한다. 관리자 사용자 `mormi_admin`과 초기 데이터베이스 `mormi_admin`은 관리 작업에만 쓴다.

접근은 두 단계로 막는다. ACG는 네트워크에서 Web/WAS와 AI VM만 5432에 닿게 하고, 각 DB 사용자의 `client_cidr`는 Private App 서브넷에서 온 로그인만 허용한다. Provider 기본값은 HA가 켜져 있어 서버가 두 대 생기므로 `ha = false`로 끈다. Rocky 8.10 기반 Cloud DB for PostgreSQL은 저장 암호화 옵션을 지원하지 않아 테스트 파일럿에서는 `storage_encryption = false`로 설정한다. [NCP PostgreSQL 가이드](https://guide.ncloud-docs.com/docs/clouddbforpostgresql-postgresqlserver)

백업은 매일 `db_backup_time`(기본 `03:00`)에 시작하고 `db_backup_retention_days`(기본 7일) 동안 보관한다. 이미지·사양·엔진 버전은 `db_image_product_code`, `db_product_code`, `db_engine_version_code`로 받고, `ncloud_postgresql_image_products`, `ncloud_postgresql_products` 데이터 소스로 조회한다. 앱 VM이 접속할 주소는 `db_private_domain` 출력으로 확인한다. [NCP Provider PostgreSQL](https://github.com/NaverCloudPlatform/terraform-provider-ncloud/blob/v4.0.7/docs/resources/postgresql.md)

첫 `apply` 전에 확인할 점이 있다.

- 규칙 리소스는 자동 ACG의 기존 규칙을 모두 바꾼다. 처음 만든 뒤 콘솔에서 이 ACG의 규칙이 위 설계와 같은지 확인한다. [NCP Cloud DB for PostgreSQL 시작](https://guide.ncloud-docs.com/docs/clouddbforpostgresql-start)
- `access_control_group_no_list`에 ACG가 하나가 아니면 `one()`에서 적용이 멈춘다. 이때는 목록을 확인하고 규칙을 붙일 ACG를 정한다.
- `backup_time`이 어느 시간대 기준인지 콘솔에서 확인한다.

DB 비밀번호는 Terraform state에 평문으로 남는다. 앱에 전달하는 방법은 배포 단계에서 정한다.

### 모델 버킷과 Container Registry

| 대상 | 관리 방법 | 설계값 |
| --- | --- | --- |
| `ncloud_objectstorage_bucket.models` | Terraform | Ladder 모델 파일과 `model-manifest.json`을 두는 비공개 버킷 `mormi-pilot-models` |
| `ncloud_objectstorage_bucket_acl.models` | Terraform | 버킷 ACL을 `private`로 고정 |
| `ncloud_objectstorage_bucket.deploy` | Terraform | 배포 요청·결과와 서비스별 비밀값 파일을 두는 비공개 버킷 `mormi-pilot-deploy` |
| Container Registry(NCR) | 콘솔 수동 | AWS ECR을 대신해 FE·BE·AI Docker 이미지를 저장 |

AWS에서는 모델을 EC2 디스크 `/opt/mormi/models`에 직접 두었다. NCP에서는 원본을 버킷에 두고, 새 AI VM이 NAT Gateway를 거쳐 같은 경로로 내려받게 한다. VM이 버킷에 접근할 인증 방법은 배포 단계에서 정한다. 버킷 이름은 NCP 전체에서 유일해야 하므로 이미 쓰이고 있으면 `model_bucket_name`을 바꾼다. Object Storage와 NCR은 콘솔에서 Object Storage 이용 신청을 마친 뒤에 쓸 수 있다.

NCP Provider 4.0.7에는 NCR 리소스가 없어 콘솔에서 만든다. NCR은 이미지를 Object Storage 버킷에 저장한다. [NCP Container Registry 사용 준비](https://guide.ncloud-docs.com/docs/containerregistry-spec)

| 항목 | 값 |
| --- | --- |
| 콘솔 경로 | Services → Containers → Container Registry → 레지스트리 생성 |
| 레지스트리 이름 | `mormi-registry` |
| 스토리지 타입 | Ncloud Storage(버킷 자동 생성, Terraform 관리 밖) |
| Public endpoint | `mormi-registry.kr.ncr.ntruss.com` |

엔드포인트는 콘솔의 레지스트리 상세 화면에 표시된 값을 쓴다. 배포 파이프라인의 ECR 이미지 주소를 이 엔드포인트로 바꾼다. 이미지 push·pull 인증 방법은 배포 단계에서 정한다. [NCP Container Registry 시작](https://guide.ncloud-docs.com/docs/containerregistry-start)

### Application Load Balancer와 HTTPS

| Terraform 리소스 | 설계값 |
| --- | --- |
| `ncloud_lb.web` | LB 서브넷의 공인 ALB `mormi-pilot-alb`. 유휴 타임아웃 70초 |
| `ncloud_lb_target_group.web` | Web/WAS VM의 Nginx `web_port`(기본 80)로 HTTP 전달. `GET /api/be/health`로 헬스체크 |
| `ncloud_lb_target_group_attachment.web` | 대상 그룹에 Web/WAS VM 연결 |
| `ncloud_lb_listener.https` | 443 HTTPS. `ssl_certificate_no` 인증서, TLS 1.2 이상, HTTP/2 |
| `ncloud_lb_listener.http` | 80 HTTP. 같은 대상 그룹으로 전달 |

헬스체크 경로는 Nginx, Next.js, Spring Boot를 모두 거친다. AI VM은 포함하지 않아 AI 장애가 사이트 전체의 대상 제외로 번지지 않는다. 프론트엔드 코드의 제한 시간은 브라우저 60초, Next.js BE 프록시 55초, BE 45초다. ALB 유휴 타임아웃은 이보다 긴 70초로 둔다.

Provider 4.0.7에는 리스너 리다이렉트 규칙이 없다. 그래서 80번도 Web/WAS VM으로 보내고 Nginx가 HTTPS로 리다이렉트한다. Nginx는 ALB가 전달한 원래 프로토콜 헤더를 보고 판단하며, 헬스체크 경로는 리다이렉트하지 않아야 한다. ALB가 보내는 헤더 이름은 첫 적용 후 확인한다.

인증서와 DNS는 콘솔에서 준비한다.

| 단계 | 위치 | 값 |
| --- | --- | --- |
| 인증서 발급 | NCP Certificate Manager | Cloud Basic `mormi-pilot-web`, `iamsam.kr`과 `www.iamsam.kr`, DNS 검증, 자동 갱신 |
| DNS 활성화 | 가비아 DNS 관리툴 | `TXT @ mormi-pilot`. 레코드가 없으면 가비아 네임서버가 조회를 거부한다 |
| 도메인 검증 | 가비아 DNS 관리툴 | Certificate Manager가 준 CNAME 두 개. 자동 갱신에 쓰이므로 지우지 않는다 |
| 서비스 연결 | 가비아 DNS 관리툴 | 적용 후 `lb_ip_list` 출력으로 `A @`를 만들고, `www`는 `iamsam.kr`로 연결 |

인증서 번호는 `ssl_certificate_no`로 받는다. ALB의 공인 IP는 Provider로 지정할 수 없어 적용 후 `lb_ip_list` 출력으로 확인한다. [NCP Certificate Manager](https://www.ncloud.com/product/security/certificateManager), [NCP Provider Load Balancer](https://github.com/NaverCloudPlatform/terraform-provider-ncloud/blob/v4.0.7/docs/resources/lb.md)

Terraform state는 노트북의 `envs/pilot/terraform.tfstate`에 둔다. 혼자 관리하는 파일럿이라 원격 state를 쓰지 않는다. state에는 DB 비밀번호와 로그인 개인 키가 평문으로 들어가므로 Git이나 공유 위치에 올리지 않고 별도로 안전하게 백업한다. 여러 사람이 적용하게 되면 비공개 버킷으로 옮긴다.

## 네트워크 모의 계획

저장소 루트에서 실행한다. `init`은 Registry에서 Provider를 받아 로컬 작업 디렉터리를 초기화한다. `validate`는 코드 구조와 Provider 스키마를 검사한다. 마지막 명령은 NCP API를 모의 Provider로 대체하고 계획 결과를 보여준다. NCP 키 없이 실행할 수 있다.

```sh
terraform -chdir=envs/pilot init -backend=false
terraform fmt -check -recursive
terraform -chdir=envs/pilot validate
terraform -chdir=envs/pilot test -verbose
```

정상 사례에서는 `Plan: 39 to add, 0 to change, 0 to destroy.`가 나온다. VPC 하나, 서브넷 다섯 개, 위 라우팅 설계의 리소스 네 개, ACG 세 개와 규칙 리소스 세 개, 로그인 키 하나와 역할별 Init Script 두 개, Web/WAS와 AI의 NIC·서버 네 개, Cloud DB 관련 리소스 일곱 개, 모델·배포 버킷과 ACL 네 개, ALB 관련 리소스 다섯 개다. `vpc.tftest.hcl`은 서브넷 배치와 잘못된 VPC 주소 거절을 확인한다. `routing.tftest.hcl`은 NAT가 Public NAT에 배치되고, Private App에 연결한 테이블의 기본 경로가 해당 NAT를 가리키는지 확인한다. `security.tftest.hcl`은 VM ACG가 위 표의 인바운드만 허용하고, `admin_cidrs`가 비어 있으면 Bastion SSH를 막는지 확인한다. `compute.tftest.hcl`은 Web/WAS와 AI의 VM·NIC가 Private App 서브넷에 있고 각자의 ACG만 쓰는지, 각 VM이 역할별 Init Script로 부팅해 배포 에이전트를 설치하고, Web VM만 Nginx 설정을 받으며, 공통 bootstrap이 앱 컨테이너를 실행하지 않는지 확인한다. `database.tftest.hcl`은 PostgreSQL이 DB 서브넷의 Rocky 8.10 기반 단일 서버이고 저장 암호화가 꺼져 있으며, 서비스별 사용자·데이터베이스와 앱 VM ACG에서 오는 5432만 허용하는지 확인한다. `storage.tftest.hcl`은 모델·배포 버킷이 비공개인지 확인한다. `loadbalancer.tftest.hcl`은 공인 ALB가 LB 서브넷에서 TLS 1.2 이상으로 HTTPS를 받아 Web/WAS VM으로 보내고, 유휴 타임아웃이 60초보다 긴지 확인한다. 실제 외부 HTTPS 통신은 VM을 띄운 뒤 검증한다.

## 실제 NCP 계획

연결 대상의 CIDR과 사용 가능한 존을 확인하고 `terraform.tfvars.example`을 `terraform.tfvars`로 복사해 값을 채운다. 최소 권한 Sub Account의 자격 증명을 `NCLOUD_ACCESS_KEY`, `NCLOUD_SECRET_KEY` 환경변수로 설정한 터미널에서 아래를 실행한다. 빈 state 기준으로 예상하는 리소스는 39개다.

```sh
terraform -chdir=envs/pilot init
terraform -chdir=envs/pilot plan -input=false
```

이 단계의 작업 범위는 `plan`까지다.

- [NCP Provider VPC 설정](https://github.com/NaverCloudPlatform/terraform-provider-ncloud/blob/v4.0.7/docs/resources/vpc.md)
- [NCP Provider 서브넷 설정](https://github.com/NaverCloudPlatform/terraform-provider-ncloud/blob/v4.0.7/docs/resources/subnet.md)
- [Terraform의 모의 Provider](https://developer.hashicorp.com/terraform/language/tests/mocking)
