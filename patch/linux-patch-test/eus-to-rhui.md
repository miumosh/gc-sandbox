# RHEL 10：EUS の RHUI から標準の RHUI への切り替え（技術検証とライセンス規約の整理）

- 作成日: 2026-12-23
- 目的: Yum サーバ（RHEL 8）が RHEL 10 のパッケージを取る先を、**EUS 10.2 の RHUI**（今の構成）から**標準（非 EUS）の RHUI** に変えられるかを確かめる。あわせて、ライセンス規約上の問題がないかを公開資料で調べる
- 想定していたやり方（ユーザー）: 標準版の RHEL 10 を立て、GPG 鍵と証明書を Yum サーバにコピーし、repo の向き先を直す
- 環境: 検証環境（`ptc-yum`：RHEL 8.10、`ptc-cli-rhel102`：RHEL 10.2 EUS）に、一時的な標準版の RHEL 10 の VM（`ptc-rhel10-std`）を足した。一時 VM は証明書を取り出した後に削除した
- 生ログ: `scripts/logs/E0-*.log`〜`E6-*.log`（Git 管理外）
- 表記: **確認済み**＝実機または公開資料の原文で確かめた、**推測**＝確かめていない（解釈を含む）。ライセンスについての記述は公開資料を読んだ上での整理で、法的な判断ではない

## 1. 結論

### 1-1. 技術面：できる。ただし「10.2 に留まる」ことはできなくなる

| # | 結論 | 確度 |
|---|---|---|
| 1 | 標準版の RHEL 10 の証明書・秘密鍵・CA を Yum サーバに置き、repo の向き先を `dist/rhel10/rhui/10` に直せば、RHEL 8 の Yum サーバで**標準の RHEL 10 のパッケージを取れる**（ユーザーの想定どおり） | 確認済み |
| 2 | **GPG 鍵は EUS 版と同じファイル**（sha256 が一致）。コピーし直す必要はない | 確認済み |
| 3 | 標準の repo（`/rhui/10/`）の中身は**最新のマイナー版（今は 10.3）**。10.2 のクライアントに配ると **10.3 へのマイナーアップグレード**になる（219 件：更新 210、新規 9） | 確認済み |
| 4 | マイナーアップグレードでは、**クライアントに入っていない新しい依存パッケージ**（`rpm-plugin-syslog`、`samba-*-libs` など）が必要になる。今のダウンロード方法（クライアントの一覧の名前だけを取る）では**依存エラーで失敗する**。一覧の名前を全部 `--resolve --alldeps` で取れば通る | 確認済み |
| 5 | 標準の repo で `10.2` を指定する（`dist/rhel10/rhui/10.2`）と 10.2 のパッケージは取れるが、**10.3 が出た時点で更新が止まっている**（例：kernel は EUS が `211.86.1`、標準の 10.2 は `211.74.1`）。セキュリティ修正が届かなくなるので、運用には使えない | 確認済み |
| 6 | 証明書を取り出した元の VM を削除した後も、コピーした証明書で RHUI から取れる。**RHUI は「どの VM が証明書を使っているか」を見ていない** | 確認済み |
| 7 | 証明書と秘密鍵が入った RHUI クライアントのパッケージ（`google-rhui-client-rhel10`、`-eus`、`-sap`）は、**Google の公開 repo から認証なしで取れる** | 確認済み |

→ **技術的に「取れる」ことと、規約上「使ってよい」ことは別の話**です（1-2）。6 と 7 から、RHUI は技術的な仕組みでは使い方を制限しておらず、守るべき線は契約（規約）で決まっていると言えます。

### 1-2. ライセンス規約：EUS から標準に変えると、リスクは下がる。ただし証明書のコピーの扱いは公開資料では決着しない

| # | 論点 | 整理 | 確度 |
|---|---|---|---|
| L1 | Google Cloud の RHEL に適用される規約 | Google の Service Specific Terms から、Red Hat の **Cloud Software Subscription Agreement（Cloud CSSA）** を参照している | 確認済み |
| L2 | 更新（Services）を使ってよい範囲 | **料金を払っている Instance のためだけ**、かつ**Google Cloud（Portal）の中だけ**（Cloud CSSA 2.1、2.2） | 確認済み（原文） |
| L3 | 標準のパッケージを、PAYG の RHEL 10 のクライアント（標準版でも EUS 版でも）に配る | どのクライアントも RHEL 10 のライセンス料を払っているので、**L2 の範囲に収まると読める** | 推測（解釈） |
| L4 | EUS のパッケージを、EUS を払っていない RHEL 10 のクライアントに配る（**今の構成で、本番に標準版のクライアントがある場合**） | EUS は追加の契約で、「該当するマイナー版を動かすすべての Unit の分を買う」必要がある（Appendix 1 の 2.7）。**払っていない Instance に EUS の更新を使うことになり、問題になる可能性が高い** | 推測（解釈） |
| L5 | 別の VM（RHEL 8 の Yum サーバ）に RHEL 10 の証明書を置いて取る | 公開資料には、**これを許す記述も禁じる記述もない**。「1 つの Unit の分を複数の Unit に使う」ことは禁止されている（Appendix 1 の 1.2(g)(ii)）ので、それに当たると読まれる余地がある。**Google／Red Hat に確認が必要** | 推測（グレー） |
| L6 | Google Cloud の外（オンプレ、他社クラウド）や、RHEL 以外・BYOS のサーバに配る | Portal の外、または料金を払っていない Instance になるので**不可**（Cloud CSSA 2.1、2.2）。BYOS は RHUI を使えない（Google の FAQ） | 確認済み（原文）＋推測 |

**まとめ**：EUS から標準に切り替えると、L4（EUS を払っていないクライアントに EUS の更新を配る）のリスクがなくなります。その意味で、**今の構成より規約上は安全な方向**です。残る論点は L5（証明書を別の VM で使うこと）だけで、これは EUS でも標準でも同じです。公開資料では決着しないので、**本番で採用する前に Google Cloud サポート（PAYG の契約窓口）に書面で確認する**ことを勧めます。質問の案は 5-5 にあります。

## 2. 背景：EUS と標準の違い

| 項目 | EUS（今の構成） | 標準 |
|---|---|---|
| イメージ | `rhel-cloud/rhel-10-2-eus` | `rhel-cloud/rhel-10`（今は 10.3） |
| ディスクのライセンス（実機） | `rhel-10-server` と **`rhel-10-server-eus`** の 2 つ | `rhel-10-server` だけ |
| RHUI クライアント | `google-rhui-client-rhel10-eus`（10.5-1） | `google-rhui-client-rhel10`（10.4-1） |
| repo ID | `rhui-rhel-10-for-x86_64-<repo>-eus-rhui-rpms` | `rhui-rhel-10-for-x86_64-<repo>-rhui-rpms` |
| URL | `…/content/eus/rhel10/rhui/$releasever/x86_64/<repo>/os` | `…/content/dist/rhel10/rhui/$releasever/x86_64/<repo>/os` |
| `$releasever` | `/etc/dnf/vars/releasever` = `10.2`（マイナー版に固定） | なし（`10` ＝最新のマイナー版） |
| repo の種類 | baseos、appstream、codeready-builder、supplementary（×rpms／debug／source＝12） | 左に **extensions** が加わる（15） |
| 中身 | 10.2 のまま、10.2 向けの修正が続く（Google の資料では EOS は 2028 年 5 月） | 新しいマイナー版が出るとそちらに進む |

Google の資料には「標準の RHEL イメージは常に最新のポイントリリースで作られ、VM をポイントリリースに固定することはできない」とあります（os-details）。マイナー版に留まりたい場合の仕組みが EUS です。

## 3. 検証の結果

### E0. 標準版の RHEL 10 の初期状態（確認済み）

| 項目 | 値 |
|---|---|
| イメージ | `rhel-10-v20261215`（ライセンス `rhel-10-server`） |
| OS／カーネル | RHEL **10.3**（Coughlan）、`6.12.0-264.25.1.el10_3` |
| RHUI クライアント | `google-rhui-client-rhel10-10.4-1.x86_64`（`/etc/pki/rhui/{ca.crt,key.pem,product/content.crt}`、`/etc/cron.daily/google-rhui-client-package-update`、`/usr/bin/rhui-set-release`） |
| `/etc/dnf/vars/` | 空（`$releasever` は `10`） |
| `rh-cloud.repo` | 15 repo すべて `enabled=1`（EUS と同じく debug／source も有効） |
| 証明書 | CN = Red Hat Update Infrastructure、シリアル `5207…09B4`、有効期限 2053-01-05 |

### E1. 証明書ごとにアクセスできる範囲（確認済み）

標準版の証明書・秘密鍵・CA を Yum サーバの `/etc/pki/rhui-rhel10-std/`（700／600、root）に、GPG 鍵を `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10-std` に置いて、baseos の `repomd.xml` を curl で取った。

| パス（`/pulp/content/content/` の後） | 証明書なし | RHEL 8 | RHEL 10.2 EUS | RHEL 10 標準 |
|---|---|---|---|---|
| `dist/rhel10/rhui/10/x86_64/baseos/os` | 403 | 403 | 403 | **200** |
| `dist/rhel10/rhui/10.2/x86_64/baseos/os` | 403 | 403 | 403 | **200** |
| `dist/rhel10/rhui/10.3/x86_64/baseos/os` | 403 | 403 | 403 | **200** |
| `eus/rhel10/rhui/10.2/x86_64/baseos/os` | 403 | 403 | **200** | 403 |
| `eus/rhel10/rhui/10.0/x86_64/baseos/os` | 403 | 403 | **200** | 403 |
| `dist/rhel8/rhui/8/x86_64/baseos/os` | 403 | **200** | 403 | 403 |
| `dist/rhel9/rhui/9/x86_64/baseos/os` | 403 | 403 | 403 | 403 |

証明書に書かれている許可パス（X.509 の拡張領域）：

| 証明書 | 許可パス |
|---|---|
| RHEL 10.2 EUS | `/content/eus/rhel10/rhui/$releasever/x86_64/{baseos,appstream,codeready-builder,supplementary}/{os,debug,source/SRPMS}`（12） |
| RHEL 10 標準 | `/content/dist/rhel10/rhui/$releasever/x86_64/{baseos,appstream,codeready-builder,extensions,supplementary}/{os,debug,source/SRPMS}`（15） |

- 標準の証明書と EUS の証明書は、**アクセスできる範囲がまったく重ならない**。標準の証明書では EUS の repo を取れず、EUS の証明書では標準の repo を取れない。
- CA（`ca.crt`）は 3 つとも別のファイルだった（sha256 が違う）。証明書・秘密鍵・CA は、必ず 3 つ組でコピーする。
- GPG 鍵（`RPM-GPG-KEY-redhat-release`、20,700 バイト）は、EUS 版と標準版で**同じ**（sha256 `d5ddf4a0…`）。

### E2. 標準の repo と EUS の repo の中身（確認済み、2026-12-23 時点）

| パッケージ | 標準 `dist/…/10` | EUS `eus/…/10.2` | 標準で 10.2 を指定 `dist/…/10.2` |
|---|---|---|---|
| redhat-release | **10.3**-15.el10 | 10.2-21.el10 | 10.2-21.el10 |
| kernel | 6.12.0-264.29.1.el10_3 | 6.12.0-211.**86**.1.el10_2 | 6.12.0-211.**74**.1.el10_2 |
| glibc | 2.39-147.el10_3.3 | 2.39-145.el10_2.2 | 2.39-145.el10_2 |
| openssl | 1:3.5.10-1.el10_3 | 1:3.5.10-1.el10_2 | 1:3.5.**8**-2.el10_2 |
| httpd | 2.4.63-20.el10_3.1 | 2.4.63-13.el10_2.10 | 2.4.63-13.el10_2.**8** |
| podman | 7:**6.1.4**-5.el10_3 | 7:5.8.2-13.el10_2 | 7:5.8.2-12.el10_2 |
| rsyslog | 8.**2604**.0-5.el10_3.4 | 8.2510.0-5.el10_2.4 | 8.2510.0-5.el10_2.2 |

| repo | `el10_2` の更新の数 | `el10_3` の更新の数 |
|---|---|---|
| 標準 baseos＋appstream | 256 | 148 |
| EUS 10.2 baseos＋appstream | **299**（10.3 が出た後も 10.2 向けの修正が増えている） | 0 |

- 標準の repo で `10.2` を指定すると 10.2 のパッケージは取れるが、**10.3 が出た時点で止まっている**。EUS には、その後に出た 10.2 向けの修正（kernel、openssl、httpd など）が入っている。
- つまり「標準の RHUI を使いながら 10.2 に留まる」と、**セキュリティ修正が届かない**。標準に切り替えるなら、マイナー版を上げていく運用（10.3、10.4…）になる。
- podman は 5.8 から 6.1 に、rsyslog は 8.2510 から 8.2604 に上がる。マイナーアップグレードでは、ミドルウェアの版も変わる（middle-install-settings.md も参照）。

### E3. 標準の RHUI から Yum サーバでダウンロード（確認済み）

`scripts/rhel10-download.sh` を、環境変数で取得元を変えられるようにした（既定は今までどおり EUS）。

```bash
sudo RHEL10_SRC=std RHEL10_BASE=/repo/RHEL10-std bash rhel10-download.sh /tmp/rhel102-client.list [追加のパッケージ…]
```

| 方法 | 結果 |
|---|---|
| ① クライアント 10.2 の一覧（432 件）の名前の最新版だけを取る（今のスクリプトの既定の動き） | 424 件、705MB、47 秒。**クライアントの更新は依存エラーで失敗**（E4） |
| ② ①に加え、一覧の名前を全部「追加のパッケージ」として渡す（`--resolve --alldeps`） | 430 件（新しい依存 6 件が増えた）、710MB、40 秒。**クライアントの更新が通る**（E4） |

- ②で、一覧に RHUI にない名前（Google のパッケージ `gce-disk-expand` など）が混ざっていると、`dnf download` が「No package available」で止まる。RHUI にある名前だけ（`repoquery` の結果と一覧の共通部分）を渡す。
- RHEL 8 の dnf 4.7 と createrepo_c で、RHEL 10.3 のパッケージも問題なく扱えた。

### E4. クライアント 10.2 EUS を標準の repo に向けた場合（確認済み。インストールはしていない）

クライアントに `enabled=0` の repo 定義を一時的に置き、`--enablerepo` で使って確かめた。最後に repo 定義を消し、クライアントは 10.2 のまま。

| 確認 | ①（一覧の名前だけ） | ②（依存もすべて） |
|---|---|---|
| `dnf check-update` | 219 件（redhat-release 10.3、kernel 264.29.1 など） | 同じ |
| `dnf update --setopt=tsflags=test`（rpm のテストトランザクション。インストールはしない） | **失敗**：`nothing provides libndr.so.6`（sssd-common が samba のライブラリを新しく必要とする）、`requires (rpm-plugin-syslog if syslog)` など 14 件の問題 | **成功**（`Transaction test succeeded`） |
| トランザクションの中身 | — | 更新 210、新規 9（kernel 一式 5、依存の `rpm-plugin-syslog`、`samba-common`、`samba-core-libs`、`samba-ndr-libs`）、636MB |
| 署名（`rpm -K`、クライアントの `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release`） | — | **219 件すべて `digests signatures OK`** |

- マイナーアップグレードでは、**新しいパッケージが依存として加わる**。クライアントの一覧にある名前だけを取る方法では足りない。②の方法で取るか、Yum サーバで依存を解決してから取る必要がある。
- `/etc/dnf/vars/releasever`（`10.2`）は、ローカル repo の URL に `$releasever` を使っていないので影響しない。

### E5. RHUI クライアントのパッケージは公開 repo にある（確認済み）

Yum サーバから、Google の公開 repo（`packages.cloud.google.com/yum/repos/google-compute-engine-el10-x86_64-stable`、証明書なしで 200）を見た。

| パッケージ | 最新版 |
|---|---|
| `google-rhui-client-rhel10` | 10.4-1 |
| `google-rhui-client-rhel10-eus` | 10.5-1 |
| `google-rhui-client-rhel10-sap` | 10.5-1 |

どれも `/etc/pki/rhui/{ca.crt,key.pem,product/content.crt}` を含みます。標準版の VM を立てなくても、技術的にはこのパッケージから証明書を取り出せます。ただし、これも規約上の扱いは 5 章と同じで、公開されていることは「使ってよい」ことを意味しません。

### E6. 元の VM を削除した後も、コピーした証明書は使える（確認済み）

一時 VM（`ptc-rhel10-std`）を `terraform apply` で削除した後、Yum サーバでコピーした証明書を使ったところ、`dist/rhel10/rhui/10` の `repomd.xml` は 200 で、`dnf repoquery` も成功した（redhat-release 10.3-15）。

→ RHUI は証明書だけを見ていて、**証明書を取り出した VM が今も動いている（料金を払っている）かは見ていない**。技術的な制限がない分、規約を守っているかどうかは利用者の運用だけで決まる。

## 4. 実装手順（標準の RHUI に切り替える場合）

### 4-1. Yum サーバ

| # | 作業 | 内容 |
|---|---|---|
| 1 | 証明書を取り出す | 標準版の RHEL 10 の PAYG の VM から `/etc/pki/rhui/ca.crt`、`/etc/pki/rhui/key.pem`、`/etc/pki/rhui/product/content.crt` を取り出す（**5 章の確認が済んでから**） |
| 2 | 置く | `/etc/pki/rhui-rhel10-std/{ca.crt,content.crt,key.pem}`（ディレクトリ 700、ファイル 600、root）。`restorecon -R` |
| 3 | GPG 鍵 | 今の `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10` と同じなので、そのまま使える |
| 4 | repo の定義 | `/etc/yum.repos.d/rh10std-rh-cloud.repo`（下の例）。**`enabled=0`**、URL に `10` を直接書く（RHEL 8 では `$releasever` が `8` になるため） |
| 5 | EUS の定義を外す | `rh10-rh-cloud.repo` と `/etc/pki/rhui-rhel10/` を消す（または残して使わない）。**EUS を払っていないクライアントに EUS の中身を配らない**ため、混ぜないことが大事 |
| 6 | ダウンロード | `RHEL10_SRC=std` で、一覧の名前を全部 `--resolve --alldeps` で取る（E3 の②） |

```ini
# /etc/yum.repos.d/rh10std-rh-cloud.repo（検証で使ったもの）
[rhui-rhel-10-for-x86_64-baseos-rhui-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - baseos from RHUI (RPMs) [standard, for download on RHEL 8]
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel10/rhui/10/x86_64/baseos/os
enabled=0
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10
sslverify=1
sslcacert=/etc/pki/rhui-rhel10-std/ca.crt
sslclientcert=/etc/pki/rhui-rhel10-std/content.crt
sslclientkey=/etc/pki/rhui-rhel10-std/key.pem

[rhui-rhel-10-for-x86_64-appstream-rhui-rpms]
（baseos と同じ。baseos を appstream に置き換える）
```

### 4-2. クライアント

| # | 作業 | 内容 |
|---|---|---|
| 1 | repo の定義 | `local-rhel10.repo` の `baseurl` を、標準のパッケージを置いたディレクトリに向ける。gpgkey はそのまま |
| 2 | 新しく作る VM | **標準のイメージ（`rhel-cloud/rhel-10`）で作る**。EUS 版のイメージで作ると、EUS の追加料金を払い続けることになる（中身は標準なので意味がない） |
| 3 | 今ある EUS 版の VM | 標準の中身を入れても規約上の問題はない（推測。EUS 版は標準のライセンスも持っている）。ただし EUS の料金はかかり続ける。ライセンスを外す手順は Google の資料に見当たらなかったので、外したいなら**標準のイメージで作り直す**のが確実 |
| 4 | `/etc/dnf/vars/releasever` | ローカル repo だけを使うなら影響しない。将来 RHUI に直接つなぐことがあるなら消しておく（`10.2` のままだと EUS の URL のまま） |

### 4-3. 運用で変わること

| 項目 | EUS（今） | 標準（切り替え後） |
|---|---|---|
| マイナー版 | 10.2 に留まる（2028 年 5 月まで） | 半年ごとに上がる（10.3、10.4…）。**上げないとセキュリティ修正が届かない**（E2） |
| パッチの範囲 | 10.2 向けの修正だけ（変更が小さい） | マイナーアップグレードを含む（**ミドルウェアの版が変わる**。新しい依存が増える） |
| ダウンロード | 一覧の名前だけでもほぼ足りた | **依存もすべて取る**（E3 の②） |
| 検証の手間 | 小さい | マイナー版が上がるたびに、アプリやミドルウェア（podman 5.8→6.1 など）の動作確認が必要 |
| 同じ時期に作った VM の版 | 10.2 にそろう | Yum サーバに置いた版にそろう（クライアント側で版を選べない） |

## 5. ライセンス・規約の整理

### 5-1. どの規約が適用されるか（確認済み）

| 順番 | 文書 | 要点 |
|---|---|---|
| 1 | Google Cloud Service Specific Terms | 「Red Hat Enterprise Linux」の項目で、Compute Engine で Google が提供する RHEL の利用は `https://www.redhat.com/licenses/cloud_cssa/` の条件に従う、としている |
| 2 | Red Hat Cloud Software Subscription Agreement（Global、2017-11）＝ **Cloud CSSA** | クラウド事業者（Service Provider）から買った Red Hat の利用者向けの契約。PAYG の RHEL はこれに当たる |
| 3 | Red Hat Product Appendix 1（2026-11 版） | Red Hat から直接買うサブスクリプションの条件（public cloud での利用も含む）。PAYG に直接は適用されないが、**用語と考え方（Unit、EUS、無断使用）の参考**になる |
| 4 | Google Cloud の RHEL の資料（FAQ、os-details） | PAYG と BYOS、EUS のライセンス、RHUI の扱い |

### 5-2. 関係する条項（原文の抜粋と要約）

**Cloud CSSA 2.1 Software Access and Services**
> "For each Instance purchased from Services Provider for use in the Portal, you will receive access to the Subscription Services. Subscription Services are provided only for your own benefit and use within the Portal."

要約：Google Cloud（Portal）で買った Instance ごとに、更新などのサービスを使える。サービスは**自分のため、かつ Google Cloud の中だけ**で使える。

**Cloud CSSA 2.2 Purchase Requirements**
> "you are required to purchase Services for each Instance"
> "If you are using any of the Services to support or maintain Instances of Red Hat or non-Red Hat software (other than Instances obtained under a paid Subscription) either within or outside the Portal, then you are required to notify Red Hat of such use and pay Red Hat the standard published software subscription fees"
> "Distributing the Subscription Services (or any portion) to a third party outside the Portal or using the Subscription Services to support a third party without paying the respective fees is a material breach of this Agreement"

要約：
- Instance ごとに買う必要がある。
- **料金を払っていない Instance** の維持に更新を使うなら、Google Cloud の中でも外でも、Red Hat に届けて料金を払う必要がある。
- 第三者への配布は重大な違反になる。

ただし同じ条項に、個々のパッケージの OSS ライセンスで認められる再配布の権利は妨げない、という注記がある。

**Cloud CSSA 6 Term, Reporting and Inspection**：Red Hat は契約期間中とその後 1 年間、利用者の設備と記録を確認できる。Google は Red Hat に利用状況を報告する。Google の os-details にも「請求先の名前、リージョン、国、SKU、合計の利用時間を Red Hat に報告する」とある。

**Appendix 1 の 1.2(g) Unauthorized Use of Subscription Services**（参考）
> "(ii) splitting or applying Subscription Services purchased for one Unit to two or more Units"

要約：1 つの Unit のために買ったサービスを、2 つ以上の Unit に分けて使うことは無断使用になる。

**Appendix 1 の 2.7 Software Lifecycle**（参考）：EUS などのライフサイクル延長のサブスクリプションを買う場合は、**該当するメジャー版またはマイナー版を動かしているすべての Unit の分**を買う必要がある。

**Appendix 1 の 4. Definitions**：「Red Hat Portal」には **RHUI** が含まれる（RHUI はソフトウェアとサービスを受け取る窓口の 1 つ、という位置づけ）。

**Google Cloud の資料**
- 「各 RHEL EUS イメージには、ベースの RHEL OS のライセンスと EUS のライセンスの 2 つが含まれる」（os-details の License）。実機では `rhel-10-server` と `rhel-10-server-eus` だった。
- 「RHEL BYOS イメージは Red Hat のリポジトリのコンテンツにアクセスできない」「Red Hat Satellite か Red Hat Subscription Management で管理する」（RHEL FAQ）。
- 「PAYG の請求はすべて Google が扱い、Red Hat と別の契約は不要」（RHEL FAQ）。

**Red Hat の資料（参考）**
- KB 23016（RHEL 7 以前のミラーの作り方）：「reposync は、そのシステムがエンタイトルされている repo しかミラーできない」「ローカルの repo は、通常は LAN 経由でほかの RHEL クライアントが使う」。ローカルミラーそのものは Red Hat が案内している使い方。ただし前提は、Red Hat に直接登録したシステム（subscription-manager）。
- EUS の説明（access.redhat.com/articles/rhel-eus）：EUS は標準のサブスクリプションへの追加（Add-on）。EUS の repo と標準の repo は、どちらか一方だけを使う。
- ライフサイクルの資料（2026 年版）：EUS は **ELCP**（Extended Lifecycle, Premium）に統合された。RHEL 10 で対象になるのは 10.2、10.4、10.6、10.8、10.10。

**見つからなかったもの**：Google と Red Hat の公開資料のどちらにも、「RHUI のパッケージをローカル repo にミラーして、ほかの PAYG の VM に配ること」と「RHUI の証明書を別の VM で使うこと」を、**はっきり許す記述も禁じる記述もなかった**。RHUI の Red Hat の資料（RHUI 5 のガイド、RHEL 10 on Google Cloud のガイド）は取得できなかった（403）。

### 5-3. 構成ごとの整理

| # | 構成 | 配る中身 | 受け取るクライアント | 整理 | 確度 |
|---|---|---|---|---|---|
| S1 | 今の構成 | EUS 10.2 | RHEL 10.2 EUS の PAYG（EUS を払っている） | 受け取る側はすべて EUS の料金を払っているので、L2 の範囲。残るのは L5 だけ | 推測 |
| S2 | 今の構成で、本番に**標準版**の RHEL 10 のクライアントがある | EUS 10.2 | EUS を払っていない VM を含む | **EUS を払っていない Instance に EUS の更新を使う**ことになる（Cloud CSSA 2.2、Appendix 1 の 2.7 の考え方）。**問題になる可能性が高い** | 推測 |
| S3 | 切り替え後（今回の提案） | 標準（10.3 以降） | RHEL 10 の PAYG（標準版、EUS 版のどちらも） | 受け取る側はすべて RHEL 10 の料金を払っているので、L2 の範囲。残るのは L5 だけ。**S1・S2 よりリスクが低い** | 推測 |
| S4 | どちらの構成でも | RHEL 10 の中身 | RHEL 8／9 の VM、Google Cloud の外、BYOS、RHEL 以外 | 料金を払っていない、または Portal の外になる。**不可** | 確認済み（原文）＋推測 |
| S5 | 標準の RHUI で 10.2 に留める（`dist/…/10.2`） | 10.2（更新が止まったもの） | — | 規約上は S3 と同じだが、**セキュリティ修正が届かない**（E2）。運用として不可 | 確認済み（技術） |

L5（Yum サーバ＝RHEL 8 の Instance で RHEL 10 の証明書を使う）の 2 つの読み方：

| 読み方 | 根拠 |
|---|---|
| 問題ない | Yum サーバは RHEL 10 を**動かしていない**（ダウンロードして保管し、配るだけ）。最終的に RHEL 10 のパッケージを使うのは、RHEL 10 の料金を払っている Instance だけ。Cloud CSSA 2.2 が問題にしているのは「料金を払っていない Instance の維持に使うこと」 |
| 問題になりうる | RHEL 10 の Instance のために発行された証明書を、別の Instance（RHEL 8）で使っている。Appendix 1 の 1.2(g)(ii)「1 つの Unit の分を 2 つ以上の Unit に使う」に当たると読まれる余地がある。証明書を取り出した VM を削除した後も使い続けると（E6）、「料金を払っている Instance のため」という前提がさらに弱くなる |

→ どちらの読み方にも根拠があり、**公開資料だけでは決められない**。Google Cloud サポートに確認するのが確実。

### 5-4. リスクを下げる運用（確認の結果を待つ間、または確認できなかった場合）

| # | 運用 | 効果 |
|---|---|---|
| R1 | **EUS の中身は、EUS を払っている VM にだけ配る**。標準と EUS の配布用 repo を分け、標準版のクライアントに EUS の repo を向けない | S2 を避ける |
| R2 | 配る先を、**Google Cloud の中で、同じ版（RHEL 10）の PAYG の VM だけ**に限る。RHEL 8／9 のクライアントに RHEL 10 の repo を向けない（技術的にも混ぜない） | S4 を避ける |
| R3 | 証明書を取り出した元の VM（RHEL 10 の PAYG）を残しておく。少なくとも、RHEL 10 の PAYG の VM が 1 台以上動いていることを条件にする | 「料金を払っている Instance のため」という説明を保ちやすい（推測） |
| R4 | **証明書をコピーしない構成にする**：RHEL 10 のパッケージは、RHEL 10 の PAYG の VM（取得用。普段は停止しておく）で `dnf download` して、Yum サーバに転送する | L5 がなくなる。各 Instance が自分の証明書だけを使う。費用は取得用の VM を動かしている時間の分（約 22 円/時。COST.md） |
| R5 | 秘密鍵（`key.pem`）を root 専用（600）にし、コピーした経路（作業端末など）に残さない | 漏れたときの影響を抑える |

**推奨**：確認の結果が出るまでは **R4（取得用の RHEL 10 の VM で取ってから転送）** を基本にするのが、規約上いちばん説明しやすい構成です。Google から「Yum サーバに置いてよい」と回答があれば、今回の検証の構成（証明書のコピー）に移ってかまいません。

### 5-5. Google Cloud サポートへの質問の案

> Compute Engine の RHEL PAYG イメージについて、次の構成が Red Hat Cloud Software Subscription Agreement と Google Cloud の利用規約に照らして問題ないかを確認させてください。
>
> 1. RHEL 10 の PAYG の VM の RHUI クライアントの証明書（`/etc/pki/rhui/` の証明書・秘密鍵・CA）を、同じプロジェクトの RHEL 8 の PAYG の VM（社内の Yum サーバ）に置き、RHEL 10 のパッケージをダウンロードすること。Yum サーバでは RHEL 10 をインストール・実行しない。
> 2. ダウンロードしたパッケージを社内の Yum サーバで公開し、同じ組織の Google Cloud の中で、インターネットに出られない RHEL 10 の PAYG の VM だけがそこから更新すること。
> 3. 上の 2 で、EUS のイメージ（`rhel-10-2-eus`）から取った EUS の repo のパッケージを、EUS のライセンスを持たない標準の RHEL 10 の PAYG の VM に配ることは許されないという理解でよいか。
> 4. 証明書を取り出した元の VM を削除した後も、コピーした証明書を使い続けてよいか。
> 5. 許されない場合、閉域の PAYG の VM に更新を配るための、Google が推奨する方法は何か（取得用の VM を版ごとに置くなど）。

## 6. 検証環境の状態（2026-12-23 の作業の後）

| 対象 | 状態 |
|---|---|
| `ptc-rhel10-std`（一時 VM） | **削除済み**（`terraform apply`。`create_rhel10_std` は既定の `false` に戻っている） |
| Yum サーバの `/etc/pki/rhui-rhel10-std/`、`/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10-std` | 残している（root 専用）。不要になったら消す |
| Yum サーバの `/etc/yum.repos.d/rh10std-rh-cloud.repo` | 残している（`enabled=0`） |
| Yum サーバの `/repo/RHEL10-std/{baseos,appstream}` | 残している（710MB、標準の 10.3）。今のクライアントの repo 定義からは参照していない |
| クライアント 10.2 | 変更なし（10.2 のまま。一時的な repo 定義は消した） |
| 作業端末 | 証明書の tar は削除した |
| `scripts/rhel10-download.sh` | `RHEL10_SRC`／`RHEL10_BASE` で取得元を選べるようにした（既定は EUS のまま） |

## 参考（読んだ資料）

- Google Cloud Service Specific Terms：https://cloud.google.com/terms/service-terms
- Red Hat Cloud Software and Services Agreement（Cloud CSSA）：https://www.redhat.com/licenses/cloud_cssa/ （英語版 PDF：GLOBAL_Cloud_Software_Subscription_Agreement_English_20171117.pdf）
- Red Hat Product Appendix 1（2026-11 版）：https://www.redhat.com/licenses/Appendix-1-English-20261103.pdf （一覧：https://www.redhat.com/en/about/appendices）
- Google Cloud：RHEL FAQ：https://docs.cloud.google.com/compute/docs/images/premium/rhel-faq
- Google Cloud：OS の詳細（RHEL、EUS、License）：https://docs.cloud.google.com/compute/docs/images/os-details
- Google Cloud：RHEL ELS ライセンスの追加：https://docs.cloud.google.com/compute/docs/images/premium/rhel/appending-els-licenses
- Google Cloud：プレミアムイメージの料金：https://cloud.google.com/compute/disks-image-pricing
- Red Hat：RHEL のライフサイクル（ELCP）：https://access.redhat.com/support/policy/updates/errata
- Red Hat：EUS の説明：https://access.redhat.com/articles/rhel-eus
- Red Hat KB 23016（reposync でのローカルミラー）：https://access.redhat.com/solutions/23016
- 取得できなかったもの：RHUI 5 のガイド、RHEL 10 on Google Cloud のガイド（docs.redhat.com が 403）、KB 7051744 の本文（ログインが必要）
