# 모르미 NCP 이관 검증 및 제한 파일럿

`envs/pilot`에는 파일럿 VPC와 서브넷 다섯 개를 정의한다. 아래 주소와 `KR-1`은 구축 후보이며 모의 계획에는 이 값을 사용한다. 실제 적용 전에 연결할 AWS VPC, 기존 NCP VPC, VPN의 주소 범위와 겹치지 않는지 확인하고 파일럿에 사용할 존을 확정한다. 현재 설정의 state backend는 로컬이며 운영 환경은 별도 state를 사용한다.

## 목표 아키텍처

VPC 이름은 `mormi-pilot-vpc`, 예제 VPC 대역은 `10.42.0.0/16`이다.

| 서브넷 이름 | 유형 / 용도 | 예제 CIDR | 배치 |
| --- | --- | --- | --- |
| `mormi-pilot-lb-subnet` | Public / LB 전용 | `10.42.0.0/24` | Application Load Balancer |
| `mormi-pilot-nat-subnet` | Public / NAT 전용 | `10.42.1.0/24` | NAT Gateway |
| `mormi-pilot-app-subnet` | Private / 일반 | `10.42.2.0/24` | Web/WAS VM(Nginx, Next.js, Spring Boot), AI VM(FastAPI Docker, LLM API 클라이언트) |
| `mormi-pilot-db-subnet` | Private / 일반 | `10.42.3.0/24` | PostgreSQL 1대 |
| `mormi-pilot-management-subnet` | Public / 일반 | `10.42.4.0/24` | 임시 Bastion |

- 사용자 HTTPS 요청은 Application Load Balancer를 거쳐 Web/WAS VM으로 들어온다. ALB 대상 포트와 헬스체크는 Nginx 설정에 맞춰 정한다.
- Web/WAS는 VPC 내부에서 AI VM을 호출하고, PostgreSQL에 TCP 5432로 접속한다. AI도 현재 `MORMI_DATABASE_URL`을 사용하므로 배포할 설정의 DB 접속 경로를 ACG 설계에 반영한다.
- Private App 서브넷의 인터넷 아웃바운드는 Public NAT Gateway로 라우팅한다. 예를 들어 AI의 외부 LLM API 호출이 이 경로를 사용한다. [NCP VPC 라우팅 설명](https://guide.ncloud-docs.com/docs/en/vpc-procedure-vpc)
- 관리자가 SSH를 쓸 때만 Bastion과 그 공인 IP를 생성한다. Bastion은 관리자 공인 IP에서, 앱 VM은 Bastion에서 오는 SSH만 허용한다. 앱 VM 초기 설정은 Init Script로 반복할 수 있게 작성한다.

현재 단계의 리소스는 VPC와 서브넷이다. 다음 단계에서 NAT Gateway와 Private App 라우팅을 연결하고, 통신 경로별 ACG를 정한다. 이후 VM 두 대와 DB를 구성하고 Web/WAS VM을 ALB 대상으로 연결한다.

## 네트워크 모의 계획

저장소 루트에서 실행한다. `init`은 Registry에서 Provider를 받아 로컬 작업 디렉터리를 초기화한다. `validate`는 코드 구조와 Provider 스키마를 검사한다. 마지막 명령은 NCP API를 모의 Provider로 대체하고 계획 결과를 보여준다. NCP 키 없이 실행할 수 있다.

```sh
terraform -chdir=envs/pilot init -backend=false
terraform fmt -check -recursive
terraform -chdir=envs/pilot validate
terraform -chdir=envs/pilot test -filter=tests/vpc.tftest.hcl -verbose
```

정상 사례에서는 `Plan: 6 to add, 0 to change, 0 to destroy.`가 나온다. VPC 하나와 서브넷 다섯 개다. `for_each`는 `network.tf`의 `local.subnets`에서 한 행마다 서브넷을 하나 만든다. 예를 들어 `app` 행의 번호 `2`는 `10.42.0.0/16`에서 `10.42.2.0/24`를 고른다. `(known after apply)`로 표시된 `vpc_no`는 VPC가 만들어져야 나오는 ID다. 두 번째 사례의 `pass`는 잘못된 VPC 주소가 예상대로 거절됐다는 뜻이다.

## 실제 NCP 계획

연결 대상의 CIDR과 사용 가능한 존을 확인하고 `terraform.tfvars.example`을 `terraform.tfvars`로 복사해 값을 채운다. 최소 권한 Sub Account의 자격 증명을 `NCLOUD_ACCESS_KEY`, `NCLOUD_SECRET_KEY` 환경변수로 설정한 터미널에서 아래를 실행한다. 빈 state 기준으로 예상하는 리소스는 6개다.

```sh
terraform -chdir=envs/pilot init
terraform -chdir=envs/pilot plan -input=false
```

이 단계의 작업 범위는 `plan`까지다.

- [NCP Provider VPC 설정](https://github.com/NaverCloudPlatform/terraform-provider-ncloud/blob/v4.0.7/docs/resources/vpc.md)
- [NCP Provider 서브넷 설정](https://github.com/NaverCloudPlatform/terraform-provider-ncloud/blob/v4.0.7/docs/resources/subnet.md)
- [Terraform의 모의 Provider](https://developer.hashicorp.com/terraform/language/tests/mocking)
