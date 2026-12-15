# complete

Docker を使うジョブと使わないジョブを、別々の CodeBuild ランナーで実行する構成です。Docker Hub のイメージは ECR のキャッシュから取得します。

| ランナー | compute type | Docker | キャッシュ | project 名を入れる Actions の変数 |
| --- | --- | --- | --- | --- |
| `docker` | `BUILD_GENERAL1_MEDIUM`（4 vCPU・7 GB） | 使える（privileged） | 使う | `CODEBUILD_DOCKER_PROJECT_NAME` |
| `standard` | `BUILD_GENERAL1_SMALL`（2 vCPU・3 GB） | 使えない | 使わない | `CODEBUILD_STANDARD_PROJECT_NAME` |

どちらのランナーも、`workflow_name_patterns` に一致するワークフローのジョブを受け付けます。ジョブをどちらで動かすかは、ジョブの `runs-on` のラベルで決まります。

## 事前に用意するもの

| もの | 作り方 | tfvars の変数 |
| --- | --- | --- |
| `AVAILABLE` の CodeConnections の接続 | [README の手順 1](../../README.md#1-github-への接続) | `github_connection_arn` |
| Docker Hub の資格情報の secret | [README の ECR pull-through cache の準備](../../README.md#準備) | `dockerhub_credential_arn` |

## 手順

```powershell
Set-Location examples/complete
Copy-Item terraform.tfvars.example terraform.tfvars
# terraform.tfvars を編集する
$env:GITHUB_TOKEN = gh auth token
terraform init
terraform apply
```

他のリポジトリへコピーして使うときは、`main.tf` の `source` を `git::https://github.com/InnovateLink-JP/terraform-aws-codebuild-github-runner.git?ref=v1.0.0`（サブモジュールは `git::https://github.com/InnovateLink-JP/terraform-aws-codebuild-github-runner.git//modules/ecr-pull-through-cache?ref=v1.0.0`）の形に変えます。

state は既定でローカルに置かれます。チームで使う場合は、`versions.tf` に backend を足します。

## ワークフロー

テストは `standard`、イメージのビルドは `docker` で動かす例です。ワークフローの `name` は `workflow_name_patterns`（既定 `^CI$`）に一致させます。

```yaml
name: CI

on: pull_request

permissions:
  contents: read

jobs:
  test:
    runs-on:
      - codebuild-${{ vars.CODEBUILD_STANDARD_PROJECT_NAME }}-${{ github.run_id }}-${{ github.run_attempt }}
      - test
    steps:
      - uses: actions/checkout@<commit SHA>
      - run: make test

  image:
    runs-on:
      - codebuild-${{ vars.CODEBUILD_DOCKER_PROJECT_NAME }}-${{ github.run_id }}-${{ github.run_attempt }}
      - image
    steps:
      - uses: actions/checkout@<commit SHA>
      - name: Log in to the ECR cache
        run: aws ecr get-login-password | docker login --username AWS --password-stdin "${DOCKERHUB_ECR_PREFIX%%/*}"
      - run: docker build --build-arg NODE_IMAGE="$DOCKERHUB_ECR_PREFIX/library/node:24" .
```

| 項目 | 内容 |
| --- | --- |
| 2 つ目のラベル（`test`・`image`） | ジョブごとに違う値にする |
| `DOCKERHUB_ECR_PREFIX` | `docker` のランナーだけに渡される環境変数。`docker.io` の代わりに付ける |
| キャッシュできるイメージ | `dockerhub_repositories` に書いたリポジトリだけ。足したら `terraform apply` する |

## 削除

```powershell
terraform destroy
```

キャッシュのイメージも消えます。接続と Docker Hub の secret は、この構成の外で作ったものなので残ります。
