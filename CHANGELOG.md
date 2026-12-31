# Changelog

## Unreleased

### 🐛 Bug Fixes

- MsGraph: send `bcc` recipients to Microsoft Graph instead of silently dropping them (#1301)

## 1.32.1

### 🔒 Security

Fixes header injection through custom address headers ([GHSA-h2cw-f72r-p5w9](https://github.com/swoosh/swoosh/security/advisories/GHSA-h2cw-f72r-p5w9)), found by Chris Purcell (L3Digital LLC) @chrisdpurcell with @Feldspar-AI-Agent.

- SMTP, ProtonBridge, Sendmail, AmazonSES, AmazonSESV2, ExAwsAmazonSES, MsGraph: `deliver/2` returns `{:error, reason}` for line breaks or NUL in the values of custom `From`, `To`, `Cc`, `Bcc` and `Reply-To` headers, on the email or on an attachment, including deliberately folded values

### ✨ Features

- Test: add `Swoosh.TestAssertions.verify_emails_on_exit!/1` to fail a test that leaves delivered emails unasserted @mvanhorn (#1285)

### 🐛 Bug Fixes

- Gmail, Mailjet, SMTP2GO, SocketLabs: return `{:error, {code, body}}` for non-JSON error responses instead of raising @dayfarer (#1297)
- Resend: fix a crash when `reply_to` is a list @dayfarer (#1296)
- Mailbox preview: show inline images with a custom `cid` @conorbronsdon (#1299)

### 🧰 Maintenance

- Require Elixir 1.17+ and OTP 27+

## 1.32.0 🎄

### ✨ Features

- Add the SMTP.com adapter @capoccias (#1275)
- Add the Sequenzy adapter @polnikale (#1277)
- Add the Amazon SES v2 adapter @go9 (#1290)
- Add the Teneo adapter @DevHeaven (#1274, #1282)

### 🐛 Bug Fixes

- API adapters: use an inline attachment's `cid`, or its filename when it has none @Vishnu-0303 (#1273)

  **Behavior change:** SendGrid, Mailtrap, SocketLabs, SparkPost, Mandrill, SMTP2GO and Mailgun used the filename even when a `cid` was set. If you set a custom `cid`, reference `cid:<your cid>` in your HTML instead of `cid:<filename>`.

- AhaSend, MailPace: wrap an inline attachment's content ID in angle brackets (#1273)
- SMTP: switch `7bit` and `8bit` text parts to quoted-printable when a line is over the 998 byte limit @NginxL (#1272)
- Keep ASCII domains in addresses as they are: `"Jane Doe <jane@example.com>"`, `"jane@example.com "` and `"jane@[192.0.2.1]"` made `deliver/2` exit since 1.19.8 @go9 (#1291)
- Mua: set the `Reply-To` header from `email.reply_to`, which was dropped before @andreas-ementio (#1284)

## 1.31.1

### 🔒 Security

Fixes SMTP command injection and email header injection ([GHSA-qvfg-97fv-4gh6](https://github.com/swoosh/swoosh/security/advisories/GHSA-qvfg-97fv-4gh6)), reported by @rubas.

- SMTP, ProtonBridge, Sendmail, AmazonSES, ExAwsAmazonSES, MsGraph: `deliver/2` returns `{:error, reason}` for control characters in addresses (including the `Sender` header) and header names, and for line breaks or NUL in attachment content types and custom `Content-Type` / `Content-Disposition` header values
- Gmail, Mua: `deliver/2` also returns `{:error, reason}` for line breaks or NUL in the subject, header values, display names, attachment filenames and content IDs, including deliberately folded header values

## 1.31.0

### ✨ Features

- Add the Cloudflare Email Sending adapter ([#1222](https://github.com/swoosh/swoosh/issues/1222)).
- Test adapter: add `fail_next_delivery/2` to simulate delivery failures (#1255)

### 🐛 Bug Fixes

- Sendmail, MsGraph: return `{:error, {type, message}}` from `deliver/2` for malformed addresses instead of raising `MatchError` @princemaple (#1263)
- AmazonSES, ExAwsAmazonSES: return `{:error, {type, message}}` from `deliver/2` for malformed addresses instead of raising `MatchError` @princemaple (#1262)
- SMTP: return `{:error, {type, message}}` from `deliver/2` for malformed addresses instead of raising `MatchError`; `type` is the gen_smtp parser stage (`:smtp_rfc5322_parse` or `:smtp_rfc5322_scan`) and `message` is its raw detail @mvanhorn (#1244, #1247, #1248)
- Raise `Swoosh.AttachmentContentError` instead of `FunctionClauseError` from `Swoosh.Attachment.get_content/2` when an attachment has neither data nor a path @princemaple (#1261)
- AmazonSES: escape the base64 raw message without per-character URI encoding (#1259)
- OhMySmtp: point the deprecation message at `Swoosh.Adapters.MailPace` (#1266)
- Brevo, Sendinblue: use `:sender_id` in the provider options example (#1267)

## 1.30.0

### 🐛 Bug Fixes

- Allow interpolated strings and function calls in `refute_email_sent/1` attributes, and support `^pin` and `_` on recipient fields @mvanhorn (#1229)
- Open links, forms and image maps in the dev mailbox email preview outside of the iframe, even while it is still loading @tamwahba (#1237)
- ZeptoMail: accept any 2xx response and send `Email.header/3` headers @obutuz (#1233)

### 🧰 Maintenance

- Allow IDNA 8.x, including use with Hackney 4.11 and later.
- Close behaviour gaps between `X.TestAssertions` and `TestAssertions` @princemaple (#1230)

## 1.29.3

### 🧰 Maintenance

- Replace the release comment action with a script that comments once per pull request

## 1.29.1

> This release was published to Hex as 1.29.2 by mistake, so there is no 1.29.1 on Hex. The GitHub release and tag are `v1.29.1`.

### 🧰 Maintenance

- Deprecate configuring Sendmail with string cmd_args. Strings are split honoring quotes, but pipes, redirects and variables are no longer interpreted.
- Run the Sendmail binary directly instead of through a shell. A relative `cmd_path` is still looked up in `PATH` but is deprecated, and a missing binary raises instead of silently returning `{:ok, %{}}`. `Swoosh.Adapters.Sendmail.cmd/2` and `shell_escape/1` are removed, and `cmd_args` now takes the email.

### 🐛 Bug Fixes

- Send Customer.io attachments as a filename-keyed object @ashabhasa (#1214)
- Fix Mailgun tags failing when the email has attachments @jadhavgaurav (#1221)

## 1.29.0

### ✨ Features

- Add authenticated MailChannels Email API adapter @ttulttul (#1206)

### 🧰 Maintenance

- Regenerate styles with Tailwind CSS @github-actions (#1208)

## 1.28.1

### 🐛 Bug Fixes

- Add CC support to Customer.io adapter

## 1.28.0

### ✨ Features

- Add TurboSMTP adapter @NewtTheWolf (#1190)

## 1.27.1

### 🐛 Bug Fixes

- Fix `Swoosh.Adapters.AmazonSES` crashing when the SES error response XML is missing an expected node @youdie006 (#1186)

## 1.27.0

### ✨ Features

- Add AhaSend adapter @Sameer1122 (#1177)

## 1.26.3

### 🔒 Security

- Fix URL path injection via unencoded sender address in MsGraph adapter (GHSA-754j-98wh-57rf / CVE-2026-54893)

## 1.26.2

### 🐛 Bug Fixes

- Fix Postmark adapter not adding the recipient name to the Reply-To header @vickz84259 (#1166)

## 1.26.1

### 🐛 Bug Fixes

- Fix inline attachment `cid` handling for Mailpit adapter @waseigo (#1155)

## 1.26.0

### ✨ Features

- Add self-hosted Mailpit adapter @waseigo (#1152)

### 📝 Documentation

- Document the new Mailpit adapter in the README

## 1.25.3

### 📝 Documentation

- Document runtime Postmark server keys @dl-alexandre (#1135)

### 🧰 Maintenance

- update to support hackney less than 5.0 @allenwyma (#1132)
- Allow usage of idna 7.x @sax (#1142)
- Fix Elixir 1.20 compilation warnings @gilbertwong96 (#1150)

## 1.25.2

### 🐛 Bug Fixes

- fix(config): prioritize runtime config for Mailer @ukashazia (#1134)

## 1.25.1

### 🐛 Bug Fixes

- Escape email content in mailbox preview UI @mogest (#1124)
- fix: assert_no_email_sent and refute_email_sent now catch deliver_many @donleandro (#1123)

## 1.25.0

### ✨ Features

- Add `Swoosh.Adapters.Sandbox` @aidalgol (#1120)

### 📝 Documentation

- Improve discoverability and HexDocs coverage for `Swoosh.Adapters.Sandbox` @copilot-swe-agent (#1121)

### 🧰 Maintenance

- Add release-published workflow to comment on released PRs @copilot-swe-agent (#1118)

## 1.24.0

### ✨ Features

- Add Azure Communication Services adapter @jamilbk (#1116)

## 1.23.1

### ✨ Features

- Add tracking options to the mailjet adapter @wkirschbaum (#1114)

### 🧰 Maintenance

- Remove unused require Logger compilation warning @wkirschbaum (#1115)

## 1.23.0

### ✨ Features

- Make `deliver/1` and `deliver/2` overridable in `Swoosh.Mailer` @copilot-swe-agent (#1109)

## 1.22.1

### 🐛 Bug Fixes

- Fix mailbox preview text-body clipping by removing negative top offset @copilot-swe-agent (#1108)

## 1.22.0

### ✨ Features

- Adapter/mailersend @cpursley (#1104)

## 1.21.0

- Bump Elixir requirement to 1.16, Erlang OTP to 26

## 1.20.1

### 🐛 Bug Fixes

- Fix Content-Transfer-Encoding for message/\* attachments @romsahel (#1096)

## 1.20.0

### ✨ Features

- feat: add a resend adapter @ceolinrenato (#1089)
  - differences from community library `:resend` can be found [in this comment](https://github.com/swoosh/swoosh/pull/1089#issuecomment-3692700369)

## 1.19.9

### ✨ Features

- add support for additional\_headers provider option in Scaleway @jaimeiniesta (#1077)
- Support specifying ip\_pool\_name data for Sendgrid #1081 @lardcanoe (#1082)

### 📝 Documentation

- Add Resend adapter to README @jtormey (#1080)


## 1.19.8

### ✨ Features

- Encode international domain names (IDNA) @jiegillet (#1070)

## 1.19.7

### 🐛 Bug Fixes

- Fix special "TEMPLATE" from option in CustomerIO adapter @maltoe (#1069)

## 1.19.6

### ✨ Features

- Add Lettermint adapter @olivermt (#1064)

## 1.19.5

### 🐛 Bug Fixes

- Support rendering `"TEMPLATE"` in the mailbox @axelson (#1059)

## 1.19.4

### ✨ Features

- Allow Customer.io to use `"TEMPLATE"` for from @axelson (#1058)

## 1.19.3

### ✨ Features

- Add deliver\_many support to Brevo adapter @linusdm (#1049)

## 1.19.2

### ✨ Features

- Escape quotes and backslashes in address names @jiegillet (#1047)
- Add Accept header to all requests made by Sendgrid adapter @sergey-elkin (#1046)
- Remove svg fill for dark mode @cmnstmntmn (#1044)

### 🧰 Maintenance

- Fix unused variable warnings in CI - Gmail Test @DuldR (#1045)

## 1.19.1

### 🐛 Bug Fixes

- Regenerate styles, fix [#1030](https://github.com/swoosh/swoosh/issues/1030)

## 1.19.0

### ✨ Features

- Redirect to latest message in mailbox if one exists @chrismccord (#1032)
- make links clickable in text email preview @SteffenDE (#1031)

### 🐛 Bug Fixes

- Specify the correct content\_disposition and content\_id @Hermanverschooten (#901)
  - fixes Mua adapter when using inline attachments

## 1.18.4

### ✨ Features

- Support dark/light mode based on system theme in dev preview mailbox @chrismccord (#1027)

## 1.18.3

### 🧰 Maintenance

- Update Req usage, preparing for v1.0 @wojtekmach (#1022)

## 1.18.2

### 🐛 Bug Fixes

- Fix: Prevent zeptomail error when receiving non json response body on 500 @atoncetti (#1017)

## 1.18.1

### ✨ Features

- Add PostUp adapter @zatchheems (#1015)

## 1.18.0

### ✨ Features

- Implement loops.so adapter @caioaao (#1012)

## 1.17.10

### 🐛 Bug Fixes

- Fix broken attachments on Scaleway adapter @olivermt (#1003)

## 1.17.9

### 🐛 Bug Fixes

- fix assets path prefix
- improve static serving config

## 1.17.8 (deprecated: broken css priv path, fixed in 1.17.9)

### 🐛 Bug Fixes

- fix priv path for css file @princemaple (#1001)

## 1.17.7 (deprecated: broken css priv path, fixed in 1.17.9)

### ✨ Feature

- fix: add csp nonce @yordis (#996)

### 🧰 Maintenance

- Compile tailwind instead of using cdn @princemaple (#998)

## 1.17.6

### ✨ Features

- Sendgrid: Support Mail Body Compression @luhagel (#971)

### 📝 Documentation

- Document how to change base\_url for CustomerIO adapter @sheharyarn (#987)
- Add JSON section to README @princemaple (#985)
- Fix doc typo in test\_assertions.ex @sevab (#983)

## 1.17.5

This release fixes a bug introduced in 1.17.4

### 🐛 Bug Fixes

- mua: fix mail.from @ruslandoga (#982)

### 📝 Documentation

- Adapters: Add documentation about setting the base\_url for ZeptoMail … @reimeri (#981)

## 1.17.4

### 🐛 Bug Fixes

- mua: fix default message-id @ruslandoga (#978)

### 🧰 Maintenance

- mua: cleanup test @ruslandoga (#938)

## 1.17.3

### ✨ Features

- feat(mailjet): add event\_payload to provider options @mrdotb (#965)
- Handle direct URL specification on MSGraph.deliver @LetThereBeDwight (#967)
- Complete Swoosh.X.TestAssertions @edgarlatorre (#924)
- Add CSS labels to email detail elements @alexslade (#956)

## 1.17.2

### ✨ Features

- fix: download attachment with the filename @RETFU (#957)

## 1.17.1

### 🐛 Bug Fixes

- Update the MSGraph Adapter Dependency @LetThereBeDwight (#955)

## 1.17.0

A new adapter for Postal, thanks to @onvlt

### ✨ Features

- Implement Postal adapter @onvlt (#949)

## 1.16.12

### ✨ Features

- Add toggle for text preview @andreicek (#947)

## 1.16.11

### ✨ Features

- mua: add Date and Message-ID headers when missing @ruslandoga (#945)

### 📝 Documentation

- Write docs for functions in Mailer \_\_using\_\_ macro  @ivanhercaz (#946)
- Explain how to recompile after installing gen\_smtp @aj-foster (#944)
- Fix typos and improve language @preciz (#943)

## 1.16.10

### 🐛 Bug Fixes

- mua: no mx when relay @ruslandoga (#934)

### 📝 Documentation

- mua: update docs @ruslandoga (#935)

## 1.16.9

### 🐛 Bug Fixes

- Fix ex\_aws region override @hellomika (#914)

## 1.16.8

### Breaking Change

`Mua` is bumped to `0.2.0`, and brings some breaking changes. The [change](https://github.com/ruslandoga/mua/pull/44) in v0.2.0 is splitting `transport_opts` into `tcp` and `ssl` specific ones since `:gen_tcp.connect` complains when it receives opts for `:ssl.connect`.

### 🧰 Maintenance

- update mua to v0.2.0 @ruslandoga (#911)

## 1.16.7

### ✨ Features

- Add support for tracking and return path domains for Mandrill @cenavarro (#906)

## 1.16.6

### ✨ Features

- add Swoosh.Adapters.ZeptoMail @gBillal (#905)

### 📝 Documentation

- Fix typo in docs @pguillory (#898)

## 1.16.5

### ✨ Features

- Add config options for AmazonSES adapter @otlaitil (#897)

## 1.16.4

### ✨ Features

- Add support for allow\_nil\_from @bernardd (#895)

### 🧰 Maintenance

- remove unstable assertion @princemaple (#892)

## 1.16.3

### ✨ Features

- Mailbox Preview: more space for the HTML preview @justincy (#882)

### 🐛 Bug Fixes

- Fix Mailgun adapter incompatibility with Finch @AndrewDryga (#883)

## 1.16.2

### 🐛 Bug Fixes

- Update `MixProject` `xref` exclusions [`MultiPart.Part`] @jbcaprell (#880)

## 1.16.1

With #877 Mailgun adapter now supports API Clients other than Hackney. Mailgun users,
please add [`:multipart`](https://hex.pm/packages/multipart) to your dependency list.

## 🐛 Bug Fixes

- Rewrite multipart functionality to use a encoding builder @krainboltgreene (#877)
- Fix Req header handling @wojtekmach (#879)

## 1.16.0

### ✨ Features

Thank you @ruslandoga very much for throwing in this gem.

- Add Swoosh.Adapters.Mua, an alternative SMTP adapter @ruslandoga (#870)

## 1.15.3

### ✨ Features

- [SMTP2GO] Pass more info down from the API response

## 1.15.2

### ✨ Features

- Add support of subaccount and tags for Mandrill @cenavarro (#860)

### 📝 Documentation

- Clarify Postmark docs about template model @TheArrowsmith (#859)

## 1.15.1

### ✨ Features

- Add support for Bandit @mtrudel (#857)

## 1.15.0

### ✨ Features

- Support multiple reply\_to in sendgrid @princemaple (#853)
- Support reply\_to in smtp2go @princemaple (#852)
- Feat mailgun multiple reply to @ghostdsb (#850)

### 📝 Documentation

- Improve docs on adapter functions and deliver_many in general

## 1.14.4

### ✨ Features

- AmazonSES: add :ses\_source option to set Source API parameter @adamu (#846)

### 📝 Documentation

- fix comma issues on adapter config samples @SirWerto (#842)

## 1.14.3

### ✨ Features

- Add template options @princemaple (#839)

### 📝 Documentation

- mention proton smtp, close #837 @princemaple (#840)

## 1.14.2

### ✨ Features

- Do not send subject to customer.io when empty @caioaao (#834)

### 📝 Documentation

- Add information about Mailtrap adapter in README.md @kalys (#833)
- Add req docs to Api Client section @krns (#831)

## 1.14.1

### ✨ Features

- Add Swoosh.ApiClient.Req @matthewlehner (#830)

## 1.14.0

### ✨ Features

- Implement Mailtrap adapter @kalys (#827)

### 📝 Documentation

- Add a note about the Tailwindcss cdn when using a CSP @Hermanverschooten (#828)

## 1.13.0

### ✨ Features

- Add Scaleway adapter @andreh11 (#825)
- Update the UI for the mailbox viewer @dsincl12 (#822)

## 1.12.0

### ✨ Features

- Implement Swoosh.Adapters.MsGraph @justindotpub (#815)

### 📝 Documentation

- Update return value in docs @princemaple (#813)

## 1.11.6

### 🐛 Bug Fixes

- Add `plug` as an explicit dependency though still optional

## 1.11.5

### 🧰 Maintenance

- Deprecate system env tuples @josevalim (#800)
- Use concatenation to build sup children @josevalim (#801)
- Compute docs lazily @josevalim (#802)

## 1.11.4

### 🐛 Bug Fixes

- Race condition on @on_load callback (#792) (quick fix in aef9cccbd)

### 📝 Documentation

- Update Mailgun docs for sandbox mode @stjhimy (#787)


## 1.11.3

### 📝 Documentation

- Fix sections on CHANGELOG @nelsonmestevao (#781)

### 🧰 Maintenance

- SendInBlue -> Brevo @princemaple (#783)


## 1.11.2

### 🐛 Bug Fixes

- Fix BCC for adapters that depend on SMTP helper @princemaple (#779)

### 📝 Documentation

- Remove unnecessary sentence from README @adamu (#776)

## 1.11.1

### 🐛 Bug Fixes

- Do not include Bcc header in delivered email @adamu (#773) Thanks heaps for the discussion and PR!

### 🧰 Maintenance

- Bump mime from 2.0.3 to 2.0.5 @dependabot (#771)

## 1.11.0

### ✨ Features

- Add experimental new test assertion module @jakub-gonet (#747)

## 1.10.3

### 🐛 Bug Fixes

#### SMTP

- Fix inline attachment showing up twice as both inline and attachment @Hermanverschooten (#769)


## 1.10.2

### 🐛 Bug Fixes

- Corrects typo in ex\_aws\_amazon\_ses.ex @paynegreen (#766)

## 1.10.1

### ✨ Features

- Allow Regexp assertions for subjects @aronisstav (#764)

### 🧰 Maintenance

- Bump finch from 0.15.0 to 0.16.0 @dependabot (#762)

## 1.10.0

### ✨ Features

- Add assert\_emails\_sent @geeksilva97 (#757)
- Add postmark inline\_css option @matehat (#759)

### 📝 Documentation

- Make Adapters.ExAwsAmazonSES easier to discover @nathanl (#749)
- Add notes about API Client @Shadowbeetle (#743)

### 🧰 Maintenance

- Move docs above maintenance @princemaple (#760)

## 1.9.1

### ✨ Features

- Add support for Protonmail Bridge @Raphexion (#739)

### 📝 Documentation

- Fix more typos @kianmeng (#736)

## 1.9.0

### ✨ New Adapter

- Add customer.io adapter @lucacorti (#734) 

## 1.8.3

**potential breaking change, fixing an unexpected behaviour**
- Make return type of deliver\_many consistent @princemaple (#733)

### 📝 Documentation
- Fix typo in contributor guidelines @nickcampbell18 (#727)

## 1.8.2

### ✨ Features

- Swoosh.Adapters.Test.delivery\_many/2 returns a list @markthequark (#721)

### 📝 Documentation

- Add missing double quote to mandrill template content sample @alvarezloaiciga (#726)

### 🧰 Maintenance

- Bump ex\_doc from 0.28.5 to 0.29.0 @dependabot (#725)

## 1.8.1

### ✨ Features

- Postmark: Support per email tracking options @Wijnand (#722)

### 🧰 Maintenance

- Bump jason from 1.3.0 to 1.4.0 @dependabot (#719)

## 1.8.0

### ✨ Features

- Prevent crashes caused by the memory GenServer restarts @KiKoS0 (#717)

### 🧰 Maintenance

- Bump ex\_aws from 2.3.4 to 2.4.0 @dependabot (#715)

## 1.7.5

Bump to require Elixir 1.11. Now official support has been updated to Elixir 1.11+ with OTP 23+

### 📝 Documentation

- doc: correct tags example for Adapters.Sendinblue @03juan (#711)

## 1.7.4

### ✨ Features

- Set attachment's ContentId in Mailjet @marcinkoziej (#709)

### 📝 Documentation

- Fix typos in gmail and socket labs adapters @zusoomro (#706)
- Fix markdown issues and typos @kianmeng (#705)

## 1.7.3

### ✨ Features

- Support assertions for headers @MatheusBuss (#702)

## 1.7.2

### ✨ Features

- add schedule\_at provider param for sendinblue @moperacz (#700)

### 📝 Documentation

- Update Telemetry example to mention errors on `:stop` @lucasmazza (#698)

### 🧰 Maintenance

- Bump ex\_aws from 2.3.2 to 2.3.3 @dependabot (#699)

## 1.7.1

### ✨ Features

- sendgrid add support for scheduling emails @shravanjoopally (#696)

### 🧰 Maintenance

- Test otp 25 @princemaple (#695)

## 1.7.0

### ✨ Features

- SMTP: Allow send email without 'To' @Danielwsx64 (#694)
- Add SMTP2GO adapter @princemaple (#687)

### 📝 Documentation

- fix module name in ExAwsAmazonSES module doc @SteffenDE (#689)

## 1.6.6

- Suppress warning about `ExAws.Config` introduced in 1.6.5 as optional dependency

## 1.6.5

- Add `Swoosh.Adapters.ExAwsAmazonSES` adapter @ascandella (#684)

## 1.6.4

- Add message_stream documentation to Postmark adapter @ntodd (#674)
- Rename Mime-Version header to MIME-Version @tcitworld (#681)

## 1.6.3

- Migrate OhMySmtp to Mailpace @princemaple (#672)

## 1.6.2

- SMTP can now utilize the new `:cid` addition in attachments, if `:cid` is
  `nil` it will fallback to original behavior and use `:filename`
- Fixed filename for inline images sent via SMTP

## 1.6.1

- Add fields to Postmark `deliver_many` response @zporter (#668)

## 1.6.0

### ✨ Features

- allow custom CIDs for inline attachments @taobojlen (#665)
- add OhMySMTP adapter @taobojlen (#663)

### 🧰 Maintenance
- Config bypass only on test @nallwhy (#650)

### 📝 Documentation

- Mention E2E tests @princemaple (#664)
- Add configuration options to Mailgun documentation @Zurga (#652)
- Add example to Dyn adapter @kianmeng (#647)
- Add provider options for Sparkpost @kianmeng (#646)
- Add provider options doc for socketlabs @kianmeng (#645)
- Update provider options doc for Sendinblue @kianmeng (#644)
- Update provider options doc for Sendgrid @kianmeng (#643)
- Update provider options doc for Postmark @kianmeng (#642)
- Add provider options doc for Mandrill adapter @kianmeng (#641)
- Add provider options doc for Mailjet @kianmeng (#640)
- Update provider options doc for Mailgun adapter @kianmeng (#639)
- Add provider options doc for Amazon SES adapter @kianmeng (#638)
- Correct sample configuration for gmail adapter @aarongraham (#637)
- Clarify that you need to add :gen_smtp as a dependency @Hermanverschooten (#635)

### New Contributors

- @Hermanverschooten made their first contribution in https://github.com/swoosh/swoosh/pull/635
- @aarongraham made their first contribution in https://github.com/swoosh/swoosh/pull/637
- @nallwhy made their first contribution in https://github.com/swoosh/swoosh/pull/650
- @Zurga made their first contribution in https://github.com/swoosh/swoosh/pull/652
- @taobojlen made their first contribution in https://github.com/swoosh/swoosh/pull/663

**Full Changelog**: https://github.com/swoosh/swoosh/compare/v1.5.2...v1.6.0

## 1.5.2

### Fixes

- Fix closing tag @feld (#634)

## 1.5.1

### ✨ Features

- Adding support for inline attachments preview in MailboxPreview @theodowling (#628)

### 📝 Documentation

- Fixing Typo @Orijhins (#629)
- Further cleanup async section @josevalim (#621)
- Build upon async emails section @josevalim (#620)
- Fix typos @kianmeng (#618)
- Fix a few typos in the docs @nickjj (#617)

## 1.5.0

### ✨ Features

- Add telemetry to `Mailer.deliver` \& `Mailer.deliver_many` @joshnuss (#614)

### 📝 Documentation

- Improve README.md - mention `api_client` as false @philss (#610)

## 1.4.0

### Add `Swoosh.ApiClient.Finch`

You can configure what API Client to use by setting the config. Swoosh comes with
`Swoosh.ApiClient.Hackney` and `Swoosh.ApiClient.Finch`

```elixir
config :swoosh, :api_client, MyAPIClient
```

It defaults to use `:hackney` with `Swoosh.ApiClient.Hackney`. To use `Finch`,
add the below config

```elixir
config :swoosh, :api_client, Swoosh.ApiClient.Finch
```

To use `Swoosh.ApiClient.Finch` you also need to start `Finch`, either in your
supervision tree

```elixir
children = [
  {Finch, name: Swoosh.Finch}
]
```

or somehow manually, and very rarely dynamically

```elixir
Finch.start_link(name: Swoosh.Finch)
```

If a name different from `Swoosh.Finch` is used, or you want to use an existing
Finch instance, you can provide the name via the config.

```elixir
config :swoosh,
  api_client: Swoosh.ApiClient.Finch,
  finch_name: My.Custom.Name
```

[Pre-1.4 changelogs](https://github.com/swoosh/swoosh/blob/v1.3.11/CHANGELOG.md)
