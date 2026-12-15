# terraform-aws-codebuild-github-runner

GitHub Actions のジョブを、AWS CodeBuild の一時的な self-hosted runner で実行する Terraform module です。1 回の module 呼び出しで、ランナーを 1 つ（CodeBuild project 1 つ）作ります。Docker Hub のイメージを ECR 経由で取得する pull-through cache の module も含みます。

| module | 場所 | 作るもの |
| --- | --- | --- |
| ランナー | ルート | CodeBuild project、IAM ロール、CloudWatch Logs、CodeBuild と GitHub の webhook、Actions の変数（任意） |
| ECR pull-through cache | [`modules/ecr-pull-through-cache`](modules/ecr-pull-through-cache) | pull-through cache rule、キャッシュ用の ECR リポジトリ、ライフサイクルポリシー |

| 使用例 | 内容 |
| --- | --- |
| [`examples/complete`](examples/complete) | Docker を使うジョブ用（キャッシュあり）と使わないジョブ用の 2 つのランナー。tfvars を埋めれば適用できる |

## 構成

```mermaid
flowchart LR
    subgraph GH["GitHub リポジトリ"]
        WF["ジョブ<br/>runs-on: codebuild-…"]
        HOOK["webhook<br/>workflow_job"]
        VAR["Actions の変数<br/>（project 名）"]
    end
    APP["AWS Connector for GitHub<br/>（GitHub App、owner ごと）"]
    subgraph AWS["AWS アカウント・リージョン"]
        CONN["CodeConnections の接続<br/>（module の外で作る）"]
        subgraph MOD["ランナーの module"]
            CB["CodeBuild project"]
            ROLE["IAM ロール"]
            LOGS["CloudWatch Logs"]
        end
        subgraph CACHE["modules/ecr-pull-through-cache"]
            ECR["ECR リポジトリ"]
        end
    end
    HUB["Docker Hub"]
    WF -->|ジョブがキューに入る| HOOK -->|payload| CB
    CB -->|GetConnectionToken| CONN --> APP
    CB -.->|一時 runner として登録しジョブを実行| WF
    CB -->|pull| ECR -->|未取得のイメージを取り込む| HUB
```

1 build が 1 ジョブを実行し、ジョブが終わると runner は消えます。

## 前提

| 必要なもの | 条件 |
| --- | --- |
| Terraform | 1.11 以上。provider は `hashicorp/aws ~> 6.0`、`integrations/github ~> 6.0` |
| AWS CLI と認証 | AWS CLI v2。`AWS_PROFILE` などで対象アカウントに認証し、`aws sts get-caller-identity` で確かめる |
| AWS の権限 | IAM、CodeBuild、CodeConnections、CloudWatch Logs を作れる権限。キャッシュを使う場合は ECR と、初回だけ `iam:CreateServiceLinkedRole` |
| GitHub の権限 | 対象リポジトリの admin。接続の承認は、organization 所有なら organization の owner、個人所有ならリポジトリの owner が行う |
| リポジトリ | private。organization 所有の場合は、organization の Actions の設定で self-hosted runner が許可されている |
| CodeBuild の source credential | 対象リージョンに、アカウント既定の GitHub の source credential がない（`aws codebuild list-source-credentials` で確かめる） |
| github provider | `owner` に対象リポジトリの owner を設定する。認証は環境変数 `GITHUB_TOKEN`。`gh auth token` のトークン（`repo` scope）で足りる。fine-grained token の場合は、対象リポジトリの Webhooks と Variables に Read and write |

## 使い方

| 手順 | 作業場所 | 完了の条件 |
| --- | --- | --- |
| [1](#1-github-への接続) | AWS CLI → AWS コンソール → GitHub | 接続が `AVAILABLE`。GitHub の Installed GitHub Apps に AWS Connector for GitHub があり、対象リポジトリにアクセスできる |
| [2](#2-module-を呼ぶ) | Terraform | `terraform apply` が終わり、GitHub に webhook ができている |
| [3](#3-ワークフローの-runs-on) | ワークフロー | ジョブの `runs-on` がランナーのラベルを指す |
| [4](#4-動作確認) | GitHub・AWS コンソール | ジョブが CodeBuild で完了する |

[`examples/complete`](examples/complete) を使う場合も、手順 1 を済ませてから、その README の手順で手順 2 と 3 を行います。

### 1. GitHub への接続

接続は module の外で作ります。作った直後は `PENDING` で、AWS コンソールで承認するまで module の適用に使えません。

```powershell
aws codeconnections create-connection --region ap-northeast-1 --provider-type GitHub --connection-name my-app-github --query ConnectionArn --output text
```

出力された ARN を、手順 2 の `github_connection_arn` に使います。続けて承認します。承認は CLI ではできません。

1. AWS コンソールの Developer Tools → Settings → Connections を開き、画面右上のリージョンが接続のリージョンと同じことを確かめる。
2. 接続（Status: Pending）を選び、**Update pending connection** を押す。
3. GitHub の承認画面が出た場合は、**Authorize AWS Connector for GitHub** を押す。
4. **GitHub Apps** で対象 owner の installation を選ぶ。ない場合は **Install a new app** を押し、**Only select repositories** で対象リポジトリだけを指定してインストールする。
5. **Connect** を押し、Status が **Available** になることを確かめる。

GitHub 側で、App がインストールされていることを確かめます。**Authorized GitHub Apps** にだけある場合は、インストールされていません。

| 所有者 | 確かめるページ |
| --- | --- |
| 個人 | `https://github.com/settings/installations` |
| organization | `https://github.com/organizations/<org>/settings/installations` |

**Installed GitHub Apps** に AWS Connector for GitHub があり、**Configure** の Repository access に対象リポジトリが含まれていれば完了です。接続からアクセスできるリポジトリは、この Repository access で決まります。

### 2. module を呼ぶ

```hcl
provider "aws" {
  region = "ap-northeast-1"
}

provider "github" {
  owner = "my-org"
}

module "runner" {
  source = "git::https://github.com/InnovateLink-JP/terraform-aws-codebuild-github-runner.git?ref=v1.0.0"

  name                   = "my-app-ci"
  github_repository      = "my-app"
  github_connection_arn  = "arn:aws:codeconnections:ap-northeast-1:123456789012:connection/00000000-0000-0000-0000-000000000000"
  workflow_name_patterns = ["^CI$"]
}
```

```powershell
$env:GITHUB_TOKEN = gh auth token
terraform init
terraform apply
```

GitHub には、event が Workflow jobs で payload URL が CodeBuild の webhook ができます（Settings → Webhooks）。`github_actions_variable_name` を指定した場合は、project 名を入れた Actions の変数もできます。

### 3. ワークフローの runs-on

`runs-on` にランナーのラベルを書きます。手順 2 の例で `name = "my-app-ci"` の場合は次のとおりです。

```yaml
name: CI

on: pull_request

jobs:
  build:
    runs-on:
      - codebuild-my-app-ci-${{ github.run_id }}-${{ github.run_attempt }}
      - build
    steps:
      - uses: actions/checkout@<commit SHA>
      - run: make test
```

| 項目 | 仕様 |
| --- | --- |
| 1 つ目のラベル | `codebuild-<project 名>-${{ github.run_id }}-${{ github.run_attempt }}`（output `runs_on_label`）。CodeBuild は自分の project 名を含まないラベルのジョブを処理しない |
| 2 つ目のラベル | ジョブごとに違う値にする。同じ run の別のジョブ用に起動した runner が、このジョブを取らないようにする |
| ワークフロー名 | ワークフローの `name`（`run-name` があれば展開後の `run-name`）が `workflow_name_patterns` のどれかに一致したときだけ build が始まる |

#### GitHub のランナーとの切り替え（任意）

リポジトリの変数 `USE_CODEBUILD_RUNNER` で、CodeBuild と GitHub が用意するランナーを切り替える書き方です。project 名は、`github_actions_variable_name = "CODEBUILD_PROJECT_NAME"` で作った変数から読みます。

```yaml
jobs:
  build:
    runs-on: >-
      ${{ vars.USE_CODEBUILD_RUNNER == 'true' && vars.CODEBUILD_PROJECT_NAME
      && fromJSON(format('["codebuild-{0}-{1}-{2}","build"]', vars.CODEBUILD_PROJECT_NAME, github.run_id, github.run_attempt))
      || 'ubuntu-24.04' }}
    steps:
      - name: Require CodeBuild project name variable
        if: vars.USE_CODEBUILD_RUNNER == 'true' && !vars.CODEBUILD_PROJECT_NAME
        run: |
          echo "::error::USE_CODEBUILD_RUNNER is true but CODEBUILD_PROJECT_NAME is not set."
          exit 1
      # ...
```

| 項目 | 仕様 |
| --- | --- |
| 切り替え | `gh variable set USE_CODEBUILD_RUNNER --body true` で CodeBuild、削除で GitHub のランナー。設定した後にキューに入るジョブから切り替わる |
| project 名の変数がないとき | `USE_CODEBUILD_RUNNER` が `true` なら、`runs-on` は `ubuntu-24.04` になり、最初のステップで失敗する |

### 4. 動作確認

対象のワークフローを実行し、次を確かめます。

| 確かめる場所 | 期待する状態 |
| --- | --- |
| GitHub Actions のジョブのログ | ジョブが CodeBuild の runner で完了している |
| AWS コンソール → CodeBuild → Build history | project にジョブごとの build がある |
| GitHub → Settings → Webhooks → Recent Deliveries | `workflow_job` の配信が成功している |

## 入力

| 名前 | 既定値 | 内容 |
| --- | --- | --- |
| `name` | なし（必須） | CodeBuild project の名前。IAM ロール（`<name>-role`）、ポリシー、ロググループ（`/aws/codebuild/<name>`）にも使う。小文字・数字・ハイフンで 2〜59 文字 |
| `github_repository` | なし（必須） | owner を除いたリポジトリ名。owner は github provider の `owner` |
| `github_connection_arn` | なし（必須） | `AVAILABLE` の CodeConnections の接続。同じアカウント・リージョンのもの |
| `workflow_name_patterns` | なし（必須） | build を始めるワークフロー名の正規表現。`^` で始まり `$` で終わる 255 文字以内。1 つ以上。`|` を含む場合は、すべての選択肢を `^` と `$` で囲む |
| `compute_type` | `BUILD_GENERAL1_SMALL` | `BUILD_GENERAL1_SMALL`・`MEDIUM`・`LARGE` |
| `privileged_mode` | `false` | Docker を使うジョブでは `true` |
| `image` | `aws/codebuild/standard:8.0` | AWS 管理の CodeBuild イメージ（`aws/codebuild/` で始まるもの） |
| `environment_variables` | `{}` | 全ジョブに渡す平文の環境変数。`CODEBUILD_` で始まる名前は使えない |
| `pull_through_cache_repository_arns` | `[]` | pull を許可する ECR リポジトリ。指定すると ECR の認証・pull・上流からの取り込みの権限がロールに加わる。ワイルドカードは使えない |
| `github_actions_variable_name` | `null` | project 名を入れる Actions の変数の名前。`null` なら作らない。`GITHUB_` で始まる名前は使えない |
| `build_timeout_minutes` | `60` | 1 build（1 ジョブ）の上限（5〜2160 分）。runner の登録と後片付けを含むので、ジョブの `timeout-minutes` より長くする |
| `queued_timeout_minutes` | `60` | build がキューで待つ上限（5〜480 分） |
| `concurrent_build_limit` | `null` | この project の同時実行数の上限（1 以上、アカウントのクォータ未満）。`null` ならアカウントのクォータだけ |
| `cloudwatch_log_retention_days` | `14` | runner のログの保持日数。ジョブの出力は GitHub のジョブのログに残る |
| `tags` | `{}` | AWS のリソースに付けるタグ |

## 出力

| 名前 | 内容 |
| --- | --- |
| `project_name`・`project_arn` | CodeBuild project |
| `role_name`・`role_arn` | CodeBuild の service role。ジョブに AWS の権限が要る場合は、このロールにポリシーを付ける |
| `log_group_name` | runner のログのロググループ |
| `github_repository_webhook_id` | GitHub の webhook の ID |
| `runs_on_label` | `runs-on` の 1 つ目のラベル |

## IAM ロールの権限

| 条件 | 許可する操作 | 対象 |
| --- | --- | --- |
| 常に | `logs:CreateLogStream`・`logs:PutLogEvents` | 自分のロググループ |
| 常に | `codeconnections:GetConnection`・`GetConnectionToken` | `github_connection_arn` |
| `pull_through_cache_repository_arns` を指定 | `ecr:GetAuthorizationToken` | `*` |
| `pull_through_cache_repository_arns` を指定 | `ecr:BatchCheckLayerAvailability`・`BatchGetImage`・`BatchImportUpstreamImage`・`GetDownloadUrlForLayer` | 指定したリポジトリ |

信頼ポリシーは、`aws:SourceAccount` を今のアカウントに、`aws:SourceArn` をこの project の ARN に限ります。

## ECR pull-through cache

Docker Hub のイメージを、同じアカウントの ECR から取得します。キャッシュするリポジトリは一覧で指定し、一覧にないリポジトリは取得できません（runner に `ecr:CreateRepository` を与えないため）。

### 準備

Docker Hub の資格情報は、Terraform の外で Secrets Manager に作ります（Terraform で作ると値が state に入るため）。

| 項目 | 値 |
| --- | --- |
| secret の名前 | `ecr-pullthroughcache/` で始める |
| JSON のキー | `username`、`accessToken`（Docker Hub の access token） |
| 場所 | ランナーと同じアカウント・リージョン |

### 呼び出し

```hcl
module "dockerhub_cache" {
  source = "git::https://github.com/InnovateLink-JP/terraform-aws-codebuild-github-runner.git//modules/ecr-pull-through-cache?ref=v1.0.0"

  repository_prefix = "docker-hub"
  credential_arn    = "arn:aws:secretsmanager:ap-northeast-1:123456789012:secret:ecr-pullthroughcache/dockerhub-AbCdEf"
  repositories      = ["library/node", "library/postgres"]
}

module "runner" {
  # ...
  privileged_mode                    = true
  pull_through_cache_repository_arns = module.dockerhub_cache.repository_arns
  environment_variables = {
    DOCKERHUB_ECR_PREFIX = module.dockerhub_cache.registry_prefix
  }
}
```

ジョブでは、ECR にログインしてから、`docker.io` の代わりに `DOCKERHUB_ECR_PREFIX` を付けて取得します。

```bash
aws ecr get-login-password | docker login --username AWS --password-stdin "${DOCKERHUB_ECR_PREFIX%%/*}"
docker pull "$DOCKERHUB_ECR_PREFIX/library/node:24"
```

### 入力と出力

| 入力 | 既定値 | 内容 |
| --- | --- | --- |
| `repositories` | なし（必須） | キャッシュする上流のリポジトリのパス（例: `library/node`）。1 つ以上 |
| `credential_arn` | `null` | 上流の資格情報の secret。Docker Hub では必須 |
| `repository_prefix` | `docker-hub` | rule とリポジトリの名前の接頭辞。アカウント・リージョンで一意 |
| `upstream_registry_url` | `registry-1.docker.io` | 上流のレジストリ |
| `image_retention_days` | `30` | 取り込んでから消すまでの日数。消えたイメージは次の pull で取り込み直す |
| `tags` | `{}` | リポジトリに付けるタグ |

| 出力 | 内容 |
| --- | --- |
| `registry_prefix` | `<account>.dkr.ecr.<region>.amazonaws.com/<repository_prefix>` |
| `repository_names`・`repository_arns` | キャッシュ用のリポジトリ |

| リポジトリの設定 | 値 |
| --- | --- |
| 暗号化 | `AES256` |
| タグ | `MUTABLE`（上流で同じタグのイメージが更新されると上書きされる） |
| スキャン | push 時のスキャン（basic scanning） |
| 削除 | `force_delete = true`。destroy や一覧から外すと、イメージごと消えて戻せない |

## 費用の目安

東京リージョン、Linux のオンデマンドの単価です（2026-12-11 時点、AWS Price List API）。

| compute type | vCPU・メモリ | 単価 |
| --- | --- | --- |
| `BUILD_GENERAL1_SMALL` | 2 vCPU・3 GB | $0.005／分 |
| `BUILD_GENERAL1_MEDIUM` | 4 vCPU・7 GB | $0.01／分 |
| `BUILD_GENERAL1_LARGE` | 8 vCPU・15 GB | $0.02／分 |

- 1 ジョブが 1 build です。build の時間は、開始の要求から終了までを分単位で切り上げます（runner の起動の時間を含みます）。
- 無料利用枠は、`general1.small` で月 100 分です。
- ほかに、CloudWatch Logs と、ECR の保存料金（東京で $0.10／GB・月）がかかります。

例: MEDIUM で月 2,000 分なら、build だけで約 $20 です。

## 制約とセキュリティ

| 項目 | 内容 |
| --- | --- |
| public リポジトリ | 使わない。フォークからの PR のワークフローが、自分の AWS アカウントの上で動く。`github_repository` が public だと `terraform plan` が止まる。確認は plan のときだけで、適用後に public にしたリポジトリは、次の plan まで build が動き続ける |
| ランナーの使い分け | PR で変えたワークフローは、レビューの前に動く。`name`・`run-name` とラベルを変えれば、そのリポジトリのどのランナーでも指定できる。PR のコードを実行するランナーより強い権限を、ほかのランナーのロールに付けない |
| ラベルによる上書き | `runs-on` のラベル（`instance-size:`・`image:`・`fleet:`・`buildspec-override:`）で、ジョブごとに project の設定を上書きできる（[label override](https://docs.aws.amazon.com/codebuild/latest/userguide/sample-github-action-runners-update-labels.html)）。大きい compute type も使えるため、使わない compute type の同時実行のクォータを上げない |
| GitHub App | AWS Connector for GitHub の installation は owner ごとに 1 つで、その owner のすべての接続が共有する。Repository access は CodeBuild で動かすリポジトリだけにする |
| 接続のトークン | service role には、runner に必須の `codeconnections:GetConnectionToken` が常に付き、ジョブは service role の認証情報を使える。ジョブが接続のトークンを取れる前提で扱う。取れた場合は、ワークフローの `permissions` と無関係に、Repository access にあるすべてのリポジトリへ届く。この権限を絞る条件キーはない（[Service Authorization Reference](https://docs.aws.amazon.com/service-authorization/latest/reference/list_awscodeconnections.html)） |
| state | state に webhook の secret が入る。state は読める人を限る |
| 同時実行数 | アカウント・リージョン・compute type ごとのクォータ（Service Quotas の `Concurrently running builds for Linux/<size> environment`）を、すべての project が共有する。超えた build は `queued_timeout_minutes` まで待ち、過ぎるとジョブに runner が割り当てられない。`concurrent_build_limit` を設定した project は、上限に達すると、新しい build は待ち行列に入らず実行されない。未設定なら、同時実行数はアカウントのクォータだけで決まる |
| ジョブの AWS 権限 | ジョブは service role の権限で AWS を操作できる。`role_name` に付けたポリシーは、そのランナーで動くすべてのジョブが使える |

## トラブルシューティング

| 症状 | 原因 | 対処 |
| --- | --- | --- |
| build が `GitHub runner JIT configuration unavailable: Repository does not exist...` で失敗する | AWS Connector for GitHub が承認（Authorized）だけでインストールされていない、または Repository access に対象リポジトリがない | [手順 1](#1-github-への接続) の installation のページを確かめる |
| webhook の配信は成功するが build ができない | ワークフロー名が `workflow_name_patterns` に一致しない | `run-name` があれば展開後の値で一致させる |
| ジョブが `Waiting for a runner` のまま進まない | `runs-on` の project 名が実在しない、またはワークフロー名が `workflow_name_patterns` に一致しない | 手順 2・3 を確かめる。切り替えの書き方なら、すぐ戻すには `USE_CODEBUILD_RUNNER` を消す |
| ジョブが `queued` のまま進まず、build のログに `The runner no longer exists on the server.` がある | runner がジョブを受け取る前に GitHub から消えた。ジョブは run 固有のラベルを待ち続ける | `gh run cancel <run_id>`（終わらなければ `gh api -X POST repos/<owner>/<repo>/actions/runs/<run_id>/force-cancel`）で取り消し、必要なら再実行する |
| 接続が `PENDING` のまま | AWS コンソールでの承認が済んでいない | [手順 1](#1-github-への接続) の承認を行う |
| アカウント既定の GitHub の source credential が見つかる | 以前に同じリージョンで CodeBuild と GitHub をつないだ | それを使う project がないことを確かめてから `aws codebuild delete-source-credentials --arn <arn>` で消す |

## 検証

| 試験 | 方法 | 結果 |
| --- | --- | --- |
| 書式 | リポジトリのルートで `terraform fmt -check -recursive` | 差分なし |
| 例の構成 | `examples/complete` で `terraform init -backend=false` → `terraform validate` | `Success! The configuration is valid.` |
| 動作 | 構築後に [手順 4](#4-動作確認) を行う | ジョブが CodeBuild で完了する |

## 止める・消す

| 操作 | 方法 | 効果 |
| --- | --- | --- |
| 切り戻し（切り替えの書き方の場合） | `gh variable delete USE_CODEBUILD_RUNNER` | `runs-on` が GitHub の用意するランナーに戻る。CodeBuild のラベルを直接書いたジョブは、引き続き CodeBuild で動く |
| 停止 | GitHub の webhook を無効にする（Settings → Webhooks → Active） | 新しい build が作られない。`terraform apply` で有効に戻る |
| 削除 | `terraform destroy` | AWS のリソースと、GitHub の webhook・変数を消す。キャッシュのイメージも消える |

削除した後は、必要に応じて接続を消し（`aws codeconnections delete-connection --connection-arn <arn>`）、Secrets Manager の secret を消し、Docker Hub の access token を失効させ、GitHub App の Repository access から対象リポジトリを外します。

## Issue と PR

Issue と PR は受け付けますが、対応するかどうかと時期は約束しません。脆弱性は [SECURITY.md](SECURITY.md) の方法で報告してください。

## ライセンス

[Apache License 2.0](LICENSE)

## 参照

- [CodeBuild-hosted GitHub Actions runner](https://docs.aws.amazon.com/codebuild/latest/userguide/action-runner.html)
- [CodeBuild-hosted GitHub Actions runner の label override](https://docs.aws.amazon.com/codebuild/latest/userguide/sample-github-action-runners-update-labels.html)
- [CodeBuild の GitHub App 接続](https://docs.aws.amazon.com/codebuild/latest/userguide/connections-github-app.html)
- [CodeBuild のクォータ](https://docs.aws.amazon.com/codebuild/latest/userguide/limits.html)
- [Amazon ECR の pull through cache](https://docs.aws.amazon.com/AmazonECR/latest/userguide/pull-through-cache.html)
