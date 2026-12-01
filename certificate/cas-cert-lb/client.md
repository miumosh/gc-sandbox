# クライアントが test.sample.com を名前解決・接続するために必要な対応

> 対象：設計書「東京・大阪 DR構成設計」の構成（限定公開ゾーン `sample.com.`、フェイルオーバーレコード `test.sample.com`）。
> 「確認済み」は 2026-11-28 の検証（[`RESULTS.md`](RESULTS.md)）で実測したもの。それ以外は、構成と公式ドキュメントに基づく説明で、実測していない。
> 関連：[`knowledge.md`](knowledge.md)（§5 DNS のフェイルオーバー、§9 端末に配るルート CA）

## 0. 全体像

```
[GCE の VM（vpc-main）] ──問い合わせ──▶ メタデータサーバ 169.254.169.254 ──▶ Cloud DNS（限定公開ゾーン sample.com.）
                                                                                    ▲
[オンプレの端末] ──▶ 社内 DNS ──条件付き転送（sample.com）──▶ 受信 IP 10.10.0.2 / 10.20.0.2（受信サーバーポリシー）
                                                                                    │
                                     応答：通常時 10.10.0.10（東京 ALB）／災対時 10.20.0.10（大阪 ALB）
```

| クライアントの場所 | 必要な対応 | 状態 |
|---|---|---|
| ① 同じ VPC（`vpc-main`）の VM | ゾーンを `vpc-main` に公開するだけ（VM 側の設定は不要） | **確認済み**（T04、T09、T10） |
| ② 別の VPC・別のプロジェクトの VM | ゾーンの公開先に追加、または DNS ピアリング | 未確認 |
| ③ オンプレの端末（VPN / Interconnect 経由） | 受信サーバーポリシー＋社内 DNS の条件付き転送＋経路 | 受信 IP ができることだけ確認（T15） |
| 全員共通（HTTPS のため） | 端末の信頼ストアにルート CA の証明書を入れる | **確認済み**（T05〜T08） |

## 1. Cloud DNS：ゾーンの設定値

コンソールの「Cloud DNS」→「ゾーンを作成」の各項目と、今回の設定値。

| 項目 | 今回の値 | 意味・注意 |
|---|---|---|
| **ゾーンのタイプ** | **限定公開**（private） | 一般公開にすると、インターネットから誰でも引ける。社内だけで使う名前なので、限定公開にする。**フェイルオーバーのヘルスチェック（内部 ALB）は、限定公開ゾーンでしか使えない** |
| **ゾーン名** | `zone-sample` | GCP の中でゾーンを指す**リソース名**（gcloud の `--zone` に使う）。小文字・数字・ハイフン。プロジェクト内で一意。**後から変えられない** |
| **DNS 名** | `sample.com.` | このゾーンが管理する**ドメイン名**（IP ではない）。末尾のドット（`.`）は付けても付けなくてもよい。`test.sample.com` などのレコードは、このゾーンの中に作る。**後から変えられない** |
| **説明** | `internal zone (drtest)` | 自由記述のメモ。動作には影響しない。用途や担当を書いておくとよい |
| **オプション** | **デフォルト（限定公開）** | レコードをこのゾーンに直接持つ、普通のゾーン。ほかの選択肢は下の表 |
| **ネットワーク** | `vpc-main`（プロジェクト `miumosh-sb-test01`） | **このゾーンを引ける VPC**。ここに入っていない VPC の VM からは見えない。複数の VPC を指定できる |
| Cloud Logging | オフ（既定） | オンにすると、問い合わせのログが残る（ログの料金がかかる）。切替訓練のときの確認には便利 |

### 1.1 「オプション」の選択肢

限定公開ゾーンの「オプション」は、**ゾーンが名前をどう解決するか**を決める。1 つのゾーンで選べるのは 1 つだけ。

| オプション | 何をするか | 今回の構成で使う場面 |
|---|---|---|
| **デフォルト（限定公開）** | レコードをこのゾーンに持ち、Cloud DNS が答える | **`sample.com.` のゾーンはこれ**（フェイルオーバーレコードを置く） |
| クエリを別のサーバーに転送する（転送ゾーン） | このドメインの問い合わせを、指定した DNS サーバ（オンプレの DNS など）に転送する | GCP の VM から**オンプレのドメイン**（例：`corp.example.local`）を引きたいとき。今回の要件にはない |
| DNS ピアリング | このドメインの問い合わせを、**別の VPC の Cloud DNS** に解決させる | **②**：別の VPC の VM から `sample.com` を引きたいとき、**利用側の VPC に**ピアリングゾーンを作り、ピア先に `vpc-main` を指定する |
| マネージド逆引き参照ゾーン | `0.10.10.in-addr.arpa.` などの逆引き（IP → 名前）を、Compute Engine の内部 DNS の情報で答える | VM の内部 IP の逆引きが必要なとき。今回の要件にはない |
| Service Directory の名前空間を使用する | Service Directory に登録したサービスを、DNS で引けるようにする | 今回の要件にはない |

### 1.2 ゾーンの中のレコード

| レコード名 | タイプ | TTL | 値 | 用途 |
|---|---|---|---|---|
| `test.sample.com.` | A | 30 | ルーティングポリシー：**フェイルオーバー**（下の表） | 業務で使う名前 |
| `tokyo.test.sample.com.` | A | 300 | `10.10.0.10` | 運用者が東京 ALB を直接確認する名前 |
| `osaka.test.sample.com.` | A | 300 | `10.20.0.10` | 運用者が大阪 ALB を直接確認する名前（切替訓練・切戻し前の確認） |

**`test.sample.com` のフェイルオーバーの設定値**

| 項目 | 値 | 注意 |
|---|---|---|
| ルーティングポリシー | フェイルオーバー（プライマリ / バックアップ） | |
| プライマリ | 東京 ALB の**転送ルール** `fr-tokyo`（asia-northeast1） | IP ではなく転送ルールで指定する。**IP だけを指定すると、ヘルスチェックされない** |
| バックアップ | **GEO** ポリシー：`asia-northeast2` → 大阪 ALB の転送ルール `fr-osaka` | バックアップは GEO 形式だけ |
| トリクル比率 | 0 | 正常時にバックアップへ流す割合（0〜1）。0 なら大阪には流さない |
| ヘルスチェック | 有効 | 見ているのは **ALB のプロキシの状態だけ**。バックエンドの VM の状態は見ない（T11、公式ドキュメント） |
| 前提 | 転送ルールのグローバルアクセスを ON | Cloud DNS のヘルスチェックに必要 |

Terraform では `dns.tf` の `google_dns_managed_zone.sample`、`google_dns_record_set.fqdn`、`google_dns_record_set.regional` がこれにあたる。

### 1.3 転送ルールを指定するのは「レコードの作成時」

ALB の転送ルールは、**ゾーンの作成時（§1）ではなく、ゾーンの中にレコードを作るとき**に指定する。

コンソールの「Cloud DNS」→ ゾーン `zone-sample` →「標準を追加」（レコードセットの作成）で、次のように入れる（画面の文言はバージョンによって少し違うことがある）。

| 項目 | 値 |
|---|---|
| DNS 名 | `test`（ゾーンの `sample.com.` が後ろに付く） |
| リソースレコードのタイプ | A |
| TTL | 30 秒 |
| ルーティングポリシー | フェイルオーバー |
| ヘルスチェック | 有効にする |
| プライマリ | ロードバランサの種類：リージョン内部アプリケーション ロードバランサ／プロジェクト・リージョン（asia-northeast1）・**転送ルール `fr-tokyo`** を選ぶ |
| バックアップ（フェイルオーバー先） | リージョン `asia-northeast2` ／ **転送ルール `fr-osaka`** を選ぶ |
| トリクル比率 | 0 |

gcloud では `--routing-policy-primary-data=fr-tokyo@asia-northeast1` と `--routing-policy-backup-data="asia-northeast2=fr-osaka@asia-northeast2"` がこれにあたる。

- 選んだ転送ルールから、IP（`10.10.0.10` / `10.20.0.10`）・ポート（443）・ネットワーク（`vpc-main`）が自動で取られる。
- 転送ルールの作り方（フロントエンド IP の予約、グローバルアクセス ON）はロードバランサ側の設定で、Cloud DNS では設定しない（`lb.tf`）。

### 1.4 大阪の LB がまだないときに、DNS をどこまで設定できるか

| DNS の設定 | 大阪の LB がなくても作れるか | 理由 |
|---|---|---|
| 限定公開ゾーン `sample.com.` | **作れる** | 必要なのは VPC（ネットワーク）だけ |
| `tokyo.test.sample.com`（普通の A レコード） | **作れる** | 東京の IP を書くだけ |
| `osaka.test.sample.com`（普通の A レコード） | 作れる（IP を書くだけ） | ただし、大阪の LB ができるまでは接続できない |
| 受信サーバーポリシー | **作れる** | VPC に対する設定 |
| `test.sample.com` のフェイルオーバー（バックアップ＝大阪の転送ルール） | **作れない**（gcloud・コンソールの場合） | 転送ルールを名前（`fr-osaka@asia-northeast2`）や一覧から選ぶため、大阪の転送ルールが実在している必要がある |

**大阪がまだないときの選択肢**

| 方法 | 内容 | 注意 |
|---|---|---|
| A. 最初は普通の A レコードにする | `test.sample.com` → `10.10.0.10`（ルーティングポリシーなし）。大阪ができたらフェイルオーバーに変える | 一番分かりやすい。その間は自動切替がない |
| B. バックアップを「ヘルスチェックなしの IP」にする | バックアップの GEO に `10.20.0.10` を IP で書く（コンソールの「ヘルスチェックなしの IPv4 アドレスを許可」） | 東京が異常になると、**大阪の準備ができていなくても**大阪の IP を返す。後で転送ルールに置き換える |
| **C. 大阪を先に作る（推奨）** | 大阪の証明書・LB まで作ってから、フェイルオーバーレコードを作る | 設計書の構築手順の順番（4. 証明書 → 5. LB → 6. DNS） |

- **おすすめは C**。フェイルオーバーは、バックアップがいつでも使える状態であることが前提のため。大阪を後から作る段取りなら、**A で始めて、大阪ができた時点でフェイルオーバーに変える**のが安全。
- Terraform の場合：今回の `dns.tf` は、フェイルオーバーレコードに転送ルールへの `depends_on` を付けているので、大阪の LB ができた後に DNS が作られる（C の順番になる）。
- 未確認：Terraform では IP・ポート・ネットワークを直接書くので、大阪の転送ルールがなくても API がレコードを受け付ける可能性はある。受け付けるかどうかも、その場合に大阪が正常・異常のどちらと判定されるかも、確認していない。

### 1.5 用語の注意：「転送」と付く 4 つの設定は別もの

| 呼び方 | 英語 | どこの設定か | 何をするか | 今回 |
|---|---|---|---|---|
| **転送ルール** | forwarding rule | **ロードバランサ**（Compute Engine） | ALB のフロントエンド（VIP・ポート）。DNS のフェイルオーバーで**参照する**のはこれ | `fr-tokyo` / `fr-osaka` を使う |
| 転送ゾーン | forwarding zone | Cloud DNS のゾーン（§1.1 の「クエリを別のサーバーに転送する」） | GCP から、オンプレなど別の DNS サーバのドメインを引く | 使わない |
| 受信クエリの転送 | inbound forwarding | Cloud DNS のサーバーポリシー（§2） | オンプレから Cloud DNS を引くための受け口（受信 IP）を作る | 使う（オンプレがある場合） |
| 代替 DNS サーバー | outbound forwarding / alternative name servers | Cloud DNS のサーバーポリシー（§2） | VPC の問い合わせを、すべて別の DNS サーバに送る | 使わない |
| （参考）条件付き転送 | conditional forwarder | **オンプレの社内 DNS** | `sample.com` の問い合わせを受信 IP に送る（§3.3） | 使う（オンプレがある場合） |

- **ファイアウォール（FW）の設定は、Cloud DNS にはない**。通信の許可が必要になるのは次の 2 か所で、どちらも Cloud DNS の外の設定。
  - オンプレ側：社内 DNS から受信 IP への UDP / TCP 53（§3.3）
  - VPC 側：業務サーバへのヘルスチェック範囲・プロキシ専用サブネットからの tcp:80（ALB 用。`network.tf` の `drtest-allow-hc-proxy`。DNS とは関係ない）
- オンプレから受信 IP への DNS の通信に、VPC のファイアウォールルール（上り）が必要かどうかは、今回は確認していない。

## 2. Cloud DNS：受信サーバーポリシー（オンプレから引くため）

オンプレの DNS が Cloud DNS に問い合わせるための**受け口（受信 IP）**を、VPC の中に作る設定。

### 2.1 設定値

コンソールの「Cloud DNS」→「DNS サーバーポリシー」→「ポリシーを作成」。

| 項目 | 今回の値 | 意味・注意 |
|---|---|---|
| 名前 | `drtest-inbound` | ポリシーのリソース名 |
| 説明 | （なし） | 自由記述 |
| **受信クエリの転送** | **オン** | オンにすると、VPC の**サブネットごとに受信 IP** が自動で作られる |
| ロギング | オフ | オンにすると、問い合わせのログが残る |
| 代替 DNS サーバー（送信） | 設定しない | VPC の VM の問い合わせを、すべて別の DNS サーバに送る設定。設定すると、**限定公開ゾーンを使わなくなる**ので、今回は使わない |
| **ネットワーク** | `vpc-main` | ポリシーを適用する VPC。**1 つの VPC に付けられるポリシーは 1 つだけ** |

Terraform では `dns.tf` の `google_dns_policy.inbound`（`enable_inbound_forwarding = true`）。

### 2.2 受信 IP の確認方法

**受信 IP は、Cloud DNS の画面やコマンドには表示されない**。Compute Engine の内部 IP アドレス（用途 `DNS_RESOLVER`）として登録されるので、そちらで確認する。

```bash
gcloud compute addresses list --filter="purpose=DNS_RESOLVER" \
  --format="table(name,address,region.basename(),subnetwork.basename())"
```

今回の結果（確認済み）：

```
NAME                             ADDRESS    REGION           SUBNET
dns-forwarding-f316493614d0d88e  10.10.0.2  asia-northeast1  snet-tokyo
dns-forwarding-2848aedf688e990d  10.20.0.2  asia-northeast2  snet-osaka
```

- `gcloud dns policies describe` に表示されるのは「受信転送が有効かどうか」だけで、IP は含まれない。Terraform の `google_dns_policy` にも、IP を返す属性はない。
- コンソールでは「VPC ネットワーク」→「IP アドレス」の内部 IP アドレスの一覧に、用途が DNS リゾルバとして表示されるはず（画面は未確認）。

### 2.3 受信 IP の性質（今回の観測）

| 性質 | 内容 |
|---|---|
| 作られる場所 | **通常のサブネットごとに 1 つ**（東京・大阪で 1 つずつ） |
| プロキシ専用サブネット | **作られない**（`snet-proxy-*` には受信 IP がなかった） |
| IP の決まり方 | 自動で割り当てられる（今回はどちらも `.2`）。**自分で指定できない** |
| 変わる可能性 | サブネットを作り直すと変わる可能性がある。作り直した後は、オンプレの DNS に登録した値を確認し直す |

## 3. クライアントの場所ごとの対応

### 3.1 ① 同じ VPC の VM（確認済み）

| 対応 | 内容 |
|---|---|
| ゾーン | §1 の「ネットワーク」に `vpc-main` を入れる |
| VM | **何もしない**。GCE の VM は、DHCP で配られるメタデータサーバ（`169.254.169.254`）に問い合わせ、そこから限定公開ゾーンが引ける |
| してはいけないこと | VM の `/etc/resolv.conf` や Windows の DNS 設定を `8.8.8.8` などに書き換える（限定公開ゾーンが見えなくなる）。社内 DNS を使う VM は、③と同じく社内 DNS から転送する |

- 切替の速さ（確認済み）：手動切替のコマンドが完了してから**約 1 秒**で、VM の応答が変わった（T09、T10）。メタデータサーバは TTL のキャッシュの影響を受けなかった。

### 3.2 ② 別の VPC・別のプロジェクトの VM（未確認）

次のどれかで対応する。

| 方法 | 設定 | 向いている場面 |
|---|---|---|
| ゾーンの公開先に追加 | §1 の「ネットワーク」に、その VPC を追加する（別プロジェクトの VPC も指定できるが、権限が必要） | VPC が少ないとき |
| DNS ピアリング | **利用側の VPC に**、`sample.com.` のピアリングゾーン（§1.1）を作り、ピア先に `vpc-main` を指定する | VPC が多いとき、管理者が別のとき |
| 共有 VPC | ホストプロジェクトの VPC に公開する | サービスプロジェクトの VM から使うとき |

- いずれの場合も、応答された VIP（`10.10.0.10` / `10.20.0.10`）に**通信が届くこと**（VPC ピアリングなどの経路）が別途必要。

### 3.3 ③ オンプレの端末（未確認）

**GCP 側**

| # | 対応 | 内容 |
|---|---|---|
| 1 | 受信サーバーポリシー | §2 のとおり。受信 IP は東京 `10.10.0.2`、大阪 `10.20.0.2` |
| 2 | 経路の広告 | Cloud Router で、VPC のサブネット（受信 IP と ALB の VIP を含む）の経路をオンプレに広告する |
| 3 | **VPC の動的ルーティングモードを「グローバル」にする** | 既定の「リージョン」では、VPN / Interconnect が東京にしかない場合、大阪のサブネットへの経路がオンプレに広告されない。今回の `vpc-main` は既定（リージョン）のまま |
| 4 | ALB のグローバルアクセス | オンプレの回線がどちらのリージョンにつながっていても、両方の VIP に届くようにする（今回の構成では ON） |
| 5 | オンプレとの回線 | **大阪側にも用意しておく**。東京の回線だけだと、東京が被災したときにつながらない |

**オンプレ側**

| # | 対応 | 内容 |
|---|---|---|
| 1 | **社内 DNS に条件付き転送を設定する** | `sample.com` の問い合わせを、**東京と大阪の両方の受信 IP** に転送する。片方だけだと、そのリージョンが被災したときに名前解決できない |
| 2 | ファイアウォール | 社内 DNS から受信 IP への **UDP / TCP 53** を許可する |
| 3 | 端末 | 社内 DNS を使うだけ（端末ごとの DNS 設定は不要） |

設定例：

```
# Windows DNS：「条件付きフォワーダー」→ 新規
#   DNS ドメイン：sample.com
#   マスターサーバーの IP：10.10.0.2、10.20.0.2

# BIND（named.conf）
zone "sample.com" {
    type forward;
    forward only;
    forwarders { 10.10.0.2; 10.20.0.2; };
};
```

**オンプレ特有の注意**

- **キャッシュ**：社内 DNS は TTL（30 秒）の間、応答をキャッシュする。切替の反映は、GCE の VM（約 1 秒）より**最大 30 秒遅れる**。社内 DNS に「最小 TTL」の設定があると、さらに延びる。切替のときに急ぐなら、社内 DNS のキャッシュをクリアする（設計書の手順 B の 3）。
- **フェイルオーバーポリシーは、オンプレからの問い合わせにも効く**と考えている（受信 IP への問い合わせにも Cloud DNS が答えるため）。ただし実測していない。

## 4. HTTPS で接続するために（全員共通）

| 対応 | 内容 |
|---|---|
| **ルート CA の証明書を、端末の信頼ストアに入れる** | `gcloud privateca roots describe root-ca --pool=root-pool --location=asia-northeast1 --format="value(pemCaCertificates)" > sample-root-ca.pem` で取り出し、GPO や MDM で「信頼されたルート証明機関」に配る |
| 配らなくてよいもの | 下位 CA の証明書（ALB が毎回送ってくる）、**秘密鍵（配らない。CAS から取り出せない）** |
| 接続先 | 業務では `test.sample.com` だけを使う。`tokyo.` / `osaka.test.sample.com` は運用者の確認用で、利用者には案内しない |
| 証明書のピン留め | しない（大阪に切り替えると、提示される証明書が変わる） |
| 要確認 | サーバ証明書に EKU の serverAuth が入っていない。macOS / iOS で接続できるか、実際の端末で確かめる（[`knowledge.md`](knowledge.md) §8.3） |

詳しい理由は [`knowledge.md`](knowledge.md) §9。

### 4.1 ルート CA の証明書を取り出す（共通）

```bash
# CAS から取り出す（PEM 形式。中身はルート CA の証明書 1 枚だけ）
gcloud privateca roots describe root-ca --pool=root-pool --location=asia-northeast1 \
  --format="value(pemCaCertificates)" > sample-root-ca.pem

# 中身と指紋を確認し、指紋を控える（配った先で同じものか照合するため）
openssl x509 -in sample-root-ca.pem -noout -subject -enddate -fingerprint -sha256
#   subject= O = Sample, CN = Sample Root CA   ← 今回の Terraform（cas.tf）の値
#   notAfter= ルート CA の有効期限（今回の設定では作成から 10 年）

# Windows 向けに DER 形式（.cer）も作っておく（PEM の .crt でも取り込めるが、.cer の方が扱いやすい）
openssl x509 -in sample-root-ca.pem -outform der -out sample-root-ca.cer
```

- 配るのは**ルート CA の証明書だけ**。下位 CA の証明書、サーバ証明書、秘密鍵は配らない（§4 の表）。
- 証明書は秘密ではないので、ファイル共有や構成管理ツールで配ってよい。ただし**すり替えられると危険**なので、配った先で指紋（SHA-256）を照合する。
- **ルート CA を作り直すと、証明書も変わる。** `terraform destroy` → `apply` で作り直した場合も同じで、配り直しが必要になる（今回の検証環境のルート CA は削除済みなので、検証時の `root.pem` はもう使えない）。

### 4.2 Windows に登録する

> 画面ごとの詳しい手順（GUI・CLI・グループ ポリシー・Intune・削除・トラブル対応）は [`client-root-cert-import-win.md`](client-root-cert-import-win.md)。

**入れる場所：「ローカル コンピューター」の「信頼されたルート証明機関」**
- 「現在のユーザー」ではなく「ローカル コンピューター」に入れる。端末のすべてのユーザーと、サービスとして動くアプリ（ユーザーのいないプロセス）が使えるようにするため。
- 「中間証明機関」には入れない（ルート CA なので）。

**台数が少ない・手で入れる場合（管理者権限で実行）**

```powershell
# PowerShell
Import-Certificate -FilePath .\sample-root-ca.cer -CertStoreLocation Cert:\LocalMachine\Root

# または コマンドプロンプト
certutil -addstore -f Root sample-root-ca.cer
```

- 画面で行う場合：`certlm.msc` →「信頼されたルート証明機関」→「証明書」を右クリック →「すべてのタスク」→「インポート」。

**台数が多い場合（推奨）**

| 管理方法 | 設定する場所 |
|---|---|
| Active Directory（グループ ポリシー） | 「コンピューターの構成」→「ポリシー」→「Windows の設定」→「セキュリティの設定」→「公開キーのポリシー」→「信頼されたルート証明機関」を右クリック →「インポート」で `sample-root-ca.cer` を取り込む。端末は次のポリシー更新（すぐ反映するなら `gpupdate /force`）で入る |
| Intune | 「デバイス」→「構成」→ プロファイルの種類「信頼済み証明書」で `sample-root-ca.cer` を指定し、保存先を「コンピューター証明書ストア - ルート」にする |

**入ったことの確認**

```powershell
Get-ChildItem Cert:\LocalMachine\Root | Where-Object Subject -like "*Sample Root CA*" |
  Format-List Subject, Thumbprint, NotAfter
# Thumbprint は SHA-1 の指紋。§4.1 の SHA-256 の指紋と照合するときは、
#   certutil -dump sample-root-ca.cer  の「Cert Hash(sha256)」を見る

curl.exe https://test.sample.com/    # Windows 標準の curl は OS の信頼ストアを使う。警告なしで HTTP 200 なら OK
```

**OS の信頼ストアを使わないアプリ（個別の対応が必要）**

| アプリ | 対応 |
|---|---|
| Edge / Chrome | 不要（OS の信頼ストアを使う） |
| Firefox | ポリシー（`policies.json`）で `"Certificates": {"ImportEnterpriseRoots": true}` にする（OS のルート証明書を読み込む）。または同じポリシーの `Install` で証明書を直接入れる |
| Java | JDK の `cacerts` に `keytool -importcert -cacerts -alias sample-root-ca -file sample-root-ca.cer` で入れる。または起動オプション `-Djavax.net.ssl.trustStoreType=Windows-ROOT` で OS の信頼ストアを使わせる |
| Python（requests） | 独自の証明書（certifi）を使うので、環境変数 `REQUESTS_CA_BUNDLE` に PEM のパスを指定する（または `pip-system-certs` などで OS の信頼ストアを使わせる） |
| Node.js | 環境変数 `NODE_EXTRA_CA_CERTS` に PEM のパスを指定する |

### 4.3 Linux（RHEL）に登録する

> 詳しい手順（Ansible での配布・確認・削除・ほかのディストリビューション）は [`client-root-cert-import-linux.md`](client-root-cert-import-linux.md)。

RHEL 7 / 8 / 9 共通。**`/etc/pki/ca-trust/source/anchors/` に置いて、`update-ca-trust` を実行する**だけ。

```bash
sudo install -m 644 -o root -g root sample-root-ca.pem /etc/pki/ca-trust/source/anchors/sample-root-ca.pem
sudo update-ca-trust extract
```

- `update-ca-trust` が、OS 全体の証明書の束（`/etc/pki/tls/certs/ca-bundle.crt` など）を作り直す。curl、wget、OpenSSL を使うアプリ、dnf などが、そのまま新しいルート CA を信頼する。
- `/etc/pki/tls/certs/ca-bundle.crt` を**直接編集しない**（`update-ca-trust` を実行すると上書きされて消える）。
- 台数が多い場合は、Ansible などで「ファイルを置く → 変わったら `update-ca-trust` を実行」を配る。
- 外すときは、`anchors/` からファイルを消して、もう一度 `update-ca-trust extract` を実行する。

**入ったことの確認**

```bash
trust list --filter=ca-anchors | grep -B1 -A3 "Sample Root CA"
curl https://test.sample.com/    # --cacert なしで HTTP 200、証明書のエラーなしなら OK
```

**OS の証明書の束を使わないアプリ（個別の対応が必要）**

| アプリ | 対応 |
|---|---|
| curl / wget / OpenSSL / dnf | 不要 |
| Java（RHEL の OpenJDK パッケージ） | 不要（`update-ca-trust` が `/etc/pki/ca-trust/extracted/java/cacerts` も作り直し、JDK はそれを参照する）。**ベンダー配布の JDK** を自分で置いた場合は、その JDK の `cacerts` に `keytool` で入れる |
| Python（pip で入れた requests） | certifi の証明書を使うので、`REQUESTS_CA_BUNDLE=/etc/pki/tls/certs/ca-bundle.crt` を設定する（RHEL のパッケージ版 `python3-requests` は OS の束を使う） |
| Node.js | `NODE_EXTRA_CA_CERTS=/etc/pki/ca-trust/source/anchors/sample-root-ca.pem` を設定する |
| コンテナ | ホストの設定は引き継がれない。イメージの中で同じ手順（RHEL / UBI 系なら上と同じ、Debian 系なら下の参考）を行う |

参考：Debian / Ubuntu（今回の検証用クライアント VM）は、`/usr/local/share/ca-certificates/sample-root-ca.crt`（拡張子は `.crt` 必須）に置いて `sudo update-ca-certificates`。今回の検証では信頼ストアに入れず、`curl --cacert /tmp/root.pem` で確認した。

### 4.4 ルート CA の入れ替え（将来）

- ルート CA の有効期限（今回の設定では 10 年）が来る前、または作り直すときは、**新旧両方のルート CA の証明書を先に配っておき**、全端末に行き渡ってから、サーバ証明書を新しいルート CA の系統に切り替える。古い方は、切り替えが終わってから外す。
- 東京・大阪の下位 CA は、どちらも同じルート CA の下にある。**大阪に切り替えても、配る証明書は変わらない**（[`knowledge.md`](knowledge.md) §9）。

## 5. 確認のしかた

| 確認すること | コマンド | 期待結果 |
|---|---|---|
| VM から引けるか（①） | `dig +short test.sample.com` | 通常時 `10.10.0.10` |
| 受信 IP から引けるか（③の GCP 側） | `dig @10.10.0.2 +short test.sample.com`、`dig @10.20.0.2 +short test.sample.com` | 通常時 `10.10.0.10`（両方とも） |
| オンプレの社内 DNS から引けるか | `nslookup test.sample.com <社内 DNS の IP>` | 通常時 `10.10.0.10` |
| HTTPS でつながるか | `curl --cacert sample-root-ca.pem https://test.sample.com/` | HTTP 200、証明書の警告なし |
| 大阪側だけを確認 | `curl https://osaka.test.sample.com/` | HTTP 200 |

- 受信 IP 経由でもフェイルオーバーが効くかは、オンプレがなくても確かめられる。別の VPC の VM から `dig @10.10.0.2 test.sample.com` を投げながら、T09 と同じ手順で切り替えればよい。

## 6. チェックリスト

- [ ] 限定公開ゾーン `sample.com.` の「ネットワーク」に、クライアントがいるすべての VPC を入れた（または DNS ピアリングを作った）
- [ ] フェイルオーバーレコードを作る前に、大阪の証明書・LB（転送ルール）まで作り終えた（まだなら、普通の A レコードで始める。§1.4）
- [ ] `test.sample.com` のプライマリ・バックアップを、**転送ルール**で指定した（IP ではなく）
- [ ] 両方の転送ルールで、グローバルアクセスを ON にした
- [ ] 受信サーバーポリシーを作り、受信 IP（東京・大阪）を `gcloud compute addresses list --filter="purpose=DNS_RESOLVER"` で控えた
- [ ] オンプレの社内 DNS に、`sample.com` の条件付き転送を**両方の受信 IP**で設定した
- [ ] VPC の動的ルーティングモードをグローバルにし、両方の受信 IP と両方の VIP への経路がオンプレに届いている
- [ ] 社内 DNS から受信 IP への UDP / TCP 53 を許可した
- [ ] オンプレとの回線を、大阪側にも用意した
- [ ] 端末の信頼ストアに、ルート CA の証明書を配った（Windows：ローカル コンピューターの「信頼されたルート証明機関」、RHEL：`/etc/pki/ca-trust/source/anchors/` ＋ `update-ca-trust`。§4.2・§4.3）
- [ ] 配ったルート CA の証明書の指紋（SHA-256）を、CAS から取り出したものと照合した（§4.1）
- [ ] OS の信頼ストアを使わないアプリ（Firefox、ベンダー配布の Java、pip の requests、Node.js、コンテナ）にも対応した
- [ ] GCE の VM の DNS 設定を書き換えていない（メタデータサーバを使っている）
