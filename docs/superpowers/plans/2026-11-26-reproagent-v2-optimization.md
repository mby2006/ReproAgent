# ReproAgent v2 优化实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 将 ReproAgent 收敛为一个可公开验证、可真实受控闭环、可审计证据与终态的 LeNet-5 × MNIST 单实验复现工作台。

**Architecture:** 保持 Next.js Web、FastAPI API 中的 LangGraph 工作流、arq/Redis transactional outbox、Supabase/PostgreSQL 与 Runner  sibling-container 执行边界不变。公共归档站与登录工作台保持两条独立交付路径；证据定位与证据支持分开建模，Card/Plan/code/attempt/report 采用追加式历史，最终报告只读取最后一次真实执行的 Plan、code 与 artifacts。

**Tech Stack:** Python 3.12+、FastAPI、Pydantic、LangGraph、arq、Redis、PostgreSQL/Supabase、Docker SDK、pytest；Next.js、React、TypeScript、Node.js 22+、pnpm 12.18.0、Node test runner；PyMuPDF、Qwen、确定性评估器。

**Spec:** `_bmad-output/planning-artifacts/reproagent-v2-optimization-roadmap.md`；权威需求为 `_bmad-output/planning-artifacts/prds/prd-ReproAgent-2026-11-25/prd.md` 与同目录 `addendum.md`；架构约束为 `_bmad-output/project-context.md`。

## Global Constraints

- 基线提交为 `4d918d94378d1eb29c852d371e847b9854362b0b`；实现前先执行 `git status --short`，保留用户已有改动。
- 范围固定为单个缩放版 LeNet-5 × MNIST 实验；不增加配对实验、OCR、其他模型/数据集、委派审核或新的自动化审核模式。
- 公共静态归档可证明“归档可演示”，不能据此宣称“完整 v2 可交付”；完整交付必须另有受控真实全栈闭环证据。
- 生成代码只能在 Runner 创建的隔离 sibling container 内执行；不得在 Agent、API、worker、Web 或其他宿主机进程中执行。
- Runner 控制服务仅内网可达，不发布宿主机端口；训练容器保持非 root、断网、drop all capabilities、no-new-privileges、只读 rootfs、CPU/内存/PID/日志/磁盘限制和硬超时。
- 训练容器不得获得宿主凭据或 Docker socket；不得绕过 RLS、服务端 ownership 检查或既有安全下载校验。
- 论文引用定位成功只证明文字存在，不证明其支持字段值；未验证的候选引用不得成为 paper evidence。
- 不得伪造证据、页码、审核人、指标、执行 trace、模型指纹或耗时记录；缩放版运行不得称为完整复现。
- Card、Plan、generated code、execution attempt、report 历史不得原地覆盖；Run 与 `execution_run_files` 可作为最终尝试投影，但必须保留独立历史。
- 只有“实验最新版本且已批准并满足 approval readiness”的 Plan 能授权新 Run；resume 只唤醒工作流，不能授予权限。
- 普通修复最多 3 次；OOM 重规划最多 2 次；关键假设变化必须停止自动重试。
- 工作流状态、Run 状态、attempt 状态、报告可用性必须分别表达；`timeout` 保留在 Run 层，工作流以 `failed + TIMEOUT` 终结；取消不得被转换为失败或成功。
- 修改 `infra/supabase/migrations/` 下的新迁移；集成测试只针对一次性本地/测试数据库，禁止对共享或生产数据库执行 reset/push。
- Python 测试默认不跑 integration；集成测试显式使用 `-m integration`。现有替代 LLM/queue/checkpointer 的 E2E 不等于真实受控验收。
- NFR-05 的 3 次测量必须使用同一镜像 digest、dataset fingerprint、seed、Plan/code hash 和资源限制，并分别记录排队、容器生命周期、训练/评估、报告生成耗时。
- UI 改动必须在浏览器中实际走通主路径与边界路径；不能只用 lint/typecheck 代替功能验收。
- 静态站深链接使用 `.html`；公共归档九个文件必须逐项匹配 manifest SHA-256。
- 每个任务以红→绿→验证→独立提交结束；提交信息说明原因，不提交密钥、账号、token 或本地产物。

---

## 文件结构与职责

### 公共归档与 Web

- `apps/web/src/app/examples/lenet-mnist/page.tsx`：公共归档身份、论文/计划/实际首屏摘要、证据导航、报告下载；不依赖登录态。
- `apps/web/src/app/papers/page.tsx`：静态模式下显示只读归档说明，不挂载 `AuthGate`。
- `apps/web/src/app/page.tsx`：将 CTA 收敛为“LeNet-5 × MNIST”，静态模式不展示工作台入口。
- `apps/web/src/components/ParameterTable.tsx`：继续作为论文/计划/实际五列表格的唯一渲染组件。
- `apps/web/src/components/WorkflowStepper.tsx`：包含 `cancelled`，区分取消、失败、完成。
- `apps/web/src/app/experiments/RunPanel.tsx`：取消现有 Run，并在 Run 创建前提供工作流取消动作。
- `apps/web/src/app/experiments/ReportPanel.tsx`：根据稳定错误码处理报告缺失/生成失败，展示 report version 与 final attempt，下载 Markdown。
- `apps/web/src/app/experiments/PlanClient.tsx`：首屏条件摘要使用评估器输出，不自行推导论文值。
- `apps/web/src/lib/api.ts`：定义结构化 `ApiError`，保留 HTTP status 与业务 code。
- `apps/web/src/lib/types.ts`：同步 grounding、attempt、report version、timing、evidence index 类型。
- `apps/web/src/lib/site.ts`：保持静态深链接 `.html` 规则。
- `apps/web/scripts/verify-artifact.mjs`：验证静态/实时产物，并逐项校验归档 manifest 九个文件。
- `apps/web/src/lib/artifact.test.mjs`：覆盖九文件成功、缺失、额外文件、篡改和 manifest 自身非法 hash。
- `apps/web/scripts/live-acceptance.mjs`：真实浏览器闭环与公开游客验收，输出本地证据。
- `apps/web/package.json`：仅在 Task 10 添加本地 `playwright-core` 验收依赖，不安装全局工具。

### Schema、证据与审核

- `packages/schemas/src/reproagent_schemas/evidence.py`：新增 grounding 状态与候选引用字段。
- `packages/schemas/src/reproagent_schemas/common.py`：审核记录增加 grounding reason/evidence change 说明。
- `packages/schemas/src/reproagent_schemas/execution.py`：新增 attempt/timing 契约并保留既有 Run 状态。
- `packages/schemas/src/reproagent_schemas/report.py`：报告引用增加 workflow、attempt、Runner 标识。
- `packages/schemas/tests/test_card.py`：证据状态、候选引用、序列化 round-trip 不变量。
- `packages/paperparse/src/reproagent_paperparse/grounding.py`：区分定位失败与定位但不支持；保存拒绝候选。
- `packages/paperparse/tests/test_grounding.py`：两个反例、正确引用保留、拒绝引用不成为 accepted evidence。
- `apps/api/src/reproagent_api/services/card_edits.py`：值变化时撤销旧引用；同值确认保留有效证据。
- `apps/api/tests/test_card_edits.py`：撤销旧引用、保留 rejected candidate、审核说明和不变量。

### 输入门禁、授权与终态

- `apps/agent/src/reproagent_agent/planning/engine.py`：保持 LeNet/MNIST guard 为单一支持范围判定源。
- `apps/agent/src/reproagent_agent/routers/plans.py`：增加稳定 support-check 响应与错误码。
- `apps/api/src/reproagent_api/clients/agent.py`：增加 support-check 客户端契约。
- `apps/api/src/reproagent_api/workflow/nodes.py`：抽取后拒绝 OCR/不支持输入，在任何 Runner 提交前终结。
- `apps/api/src/reproagent_api/workflow/graph.py`：工作流取消从任一非终态可达，保持持久化与 Runner cancel。
- `apps/api/src/reproagent_api/routers/papers.py`：支持失败时不上传提取结果、不创建可执行 Run。
- `apps/api/src/reproagent_api/routers/runs.py`：要求幂等键，透传稳定错误码，提供 attempts/report version/timing/evidence-index 查询。
- `apps/api/src/reproagent_api/services/runs.py`：Run 创建后校验保留，但数据库 RPC 成为最终原子授权边界；attempt/artifact 读取改为历史绑定。
- `apps/api/src/reproagent_api/services/reports.py`：按 final attempt 构造评估输入，追加 report version。
- `apps/api/src/reproagent_api/worker.py`：恢复时保留真实 Run 终态，不从 workflow completed 推断 success。
- `apps/api/tests/test_run_lifecycle.py`：补齐 Run FAILED/TIMEOUT 的工作流与 worker 恢复断言。
- `apps/api/tests/test_workflow_cancellation.py`：等待审核、代码生成、执行中取消的持久化与恢复。
- `infra/supabase/migrations/20261126090000_attempt_history.sql`：attempt、attempt-file、artifact attempt、timing、report version 与索引/约束。
- `infra/supabase/migrations/20261126091000_run_authorization.sql`：原子 latest-plan/approval/readiness/active-run/idempotency 授权。

### Runner、评估与验收

- `apps/runner/src/reproagent_runner/sandbox.py`：分离容器创建、启动、训练/评估、日志/清理耗时，不改变隔离参数。
- `apps/runner/src/reproagent_runner/registry.py`：记录 Runner 接收时间和排队耗时；恢复不伪造缺失阶段。
- `apps/runner/tests/test_sandbox_timing.py`：阶段耗时与非负/守恒断言。
- `apps/agent/src/reproagent_agent/evaluation/evaluator.py`：保持确定性；新增输入必须来自 final attempt 的精确 code/artifacts。
- `apps/agent/tests/test_evaluation.py`：继续作为六种 final status 与无 LLM 评估的回归基线。
- `scripts/measure_run_segments.py`：顺序创建 3 个新 Run，校验环境一致并汇总四段耗时。
- `scripts/smoke_live_v2.py`：真实 HTTP 全栈 smoke，验证不支持输入零 Runner 提交。
- `tests/integration/test_run_authorization.py`：SQL/Python 规则一致性与并发授权。
- `tests/integration/test_attempt_history.py`：修复/OOM/报告版本/历史 artifact 绑定。
- `tests/integration/test_negative_matrix.py`：失败、超时、取消、OOM、两账号 ownership、真实容器安全参数。
- `apps/web/scripts/live-acceptance.mjs`：浏览器上传→确认→批准→运行→下载同一 Run 报告。
- `scripts/check.sh`、`scripts/check_integration.sh`：接入新增自动门禁。
- `README.md`、`docs/contest-post-2026.md`：在遗留入口退役后统一为真实架构、真实支持范围和真实能力。

---

## 依赖与交付顺序

| 顺序 | 任务 | 依赖 | 独立交付物 |
|---|---|---|---|
| 1 | 公共归档身份、游客独立性与九文件校验 | 无 | 静态归档 G-01 自动门禁 |
| 2 | OCR/不支持模型或数据集零 Runner 门禁 | 无 | FR-01 失败路径 |
| 3 | 引文定位与语义支持分离 | 无 | FR-05 两个反例 |
| 4 | Card 编辑撤销旧引用并保留审核上下文 | 3 | FR-05 编辑不变量 |
| 5 | 原子 latest-plan 授权与幂等 Run 创建 | 4 | FR-07 并发/重复提交安全 |
| 6 | 终态真相、工作流取消与稳定报告错误码 | 5 | FR-11 状态正确 |
| 7 | 追加式 attempt 与 artifact 历史 | 6 | FR-10/13 历史底座 |
| 8 | 不可变 report version 与 final-attempt 评估 | 7 | FR-13/16 精确引用 |
| 9 | 恢复、安全与 ownership 负向矩阵 | 8 | G-03/G-04 自动证据 |
| 10 | 真实浏览器受控闭环 | 1–9 | G-02/G-05 真实证据 |
| 11 | 首屏论文/计划/实际摘要 | 8 | FR-15 |
| 12 | 单 Run 五类证据索引 | 8 | FR-16 |
| 13 | 四段耗时与同环境三次测量 | 8 | NFR-05 |
| 14 | 遗留消费者审计与安全退役 | 10, 12, 13 | 主路径无占位/501 |
| 15 | 文档一致性与 G-01–G-05 验收账本 | 1–14 | 发布判定 |

P0 为 Task 1–10；P1 为 Task 11–13；遗留收敛与发布一致性为 Task 14–15。Task 1 可先形成独立公共演示，但不得提前结束整个 v2。

---

### Task 1: 公共归档身份、游客独立性与九文件校验

**Files:**
- Modify: `apps/web/src/app/examples/lenet-mnist/page.tsx`
- Modify: `apps/web/src/app/papers/page.tsx`
- Modify: `apps/web/src/app/page.tsx`
- Modify: `apps/web/scripts/verify-artifact.mjs`
- Test: `apps/web/src/lib/artifact.test.mjs`
- Modify: `apps/web/public/examples/lenet/report.md` 仅在身份文案修正时
- Modify: `apps/web/public/examples/lenet/manifest.json` 仅在 `report.md` 变化时重新计算对应 hash

**Interfaces:**
- Consumes: 现有 `manifest.files` 九项 SHA-256、`conditions.json`、`prediction_examples.json`、静态模式 marker。
- Produces: `verifyArchive(staticRoot: string, archiveRelativeDir = "/examples/lenet"): ArchiveVerification`，返回 `files: Array<{path, expectedSha256, actualSha256}>`；任一失败抛出带文件路径的 Error。

- [ ] **Step 1: 扩展归档产物测试，先制造失败**

在 `apps/web/src/lib/artifact.test.mjs` 中加入九个固定文件名与 64 位 hex fixture。至少覆盖：九文件匹配通过；删除 `report.md` 失败；修改 `metrics.json` 一个字节失败；manifest 多出第十项失败；manifest 某项不是 64 位 hex 失败。公共模式测试必须断言构建 HTML 不包含 `getSession` 请求代码所对应的登录 gate 文案“登录后运行自己的实验”，且包含归档运行标识 `01993dd36ff17102` 与“缩放版”。

```js
test("archive verifier rejects a tampered metrics file", async () => {
  const root = await makeStaticFixture();
  await writeFile(join(root, "examples/lenet/metrics.json"), "{}");
  await assert.rejects(verifyArchive(root), /metrics\.json.*sha256/i);
});

test("static papers route does not mount the authenticated workbench gate", async () => {
  const html = await readFile(join(root, "papers.html"), "utf8");
  assert.doesNotMatch(html, /登录后运行自己的实验/);
  assert.match(html, /examples\/lenet-mnist\.html/);
});
```

- [ ] **Step 2: 运行测试确认失败**

```bash
cd apps/web && node --test src/lib/artifact.test.mjs
```

预期：`verifyArchive` 尚不存在，静态 `/papers` 仍渲染工作台 gate，测试失败。

- [ ] **Step 3: 实现严格九文件 verifier**

`verifyArchive` 必须读取 manifest，校验 `Object.keys(manifest.files)` 恰好为九个约定文件，文件必须是普通文件，使用 `createHash("sha256").update(await readFile(path)).digest("hex")` 逐项比较。不得使用 glob 推断清单；不得忽略额外文件。将 verifier 接入静态模式验证分支，实时构建继续验证路由与 `_next/static`。

```js
const ARCHIVE_FILES = [
  "train.py.txt", "model.py.txt", "evaluate.py.txt", "config.yaml",
  "metrics.json", "prediction_examples.json", "eval_metrics.json",
  "conditions.json", "report.md",
];

export async function verifyArchive(staticRoot, archiveRelativeDir = "/examples/lenet") {
  const dir = join(staticRoot, archiveRelativeDir);
  const manifest = JSON.parse(await readFile(join(dir, "manifest.json"), "utf8"));
  const names = Object.keys(manifest.files).sort();
  if (JSON.stringify(names) !== JSON.stringify([...ARCHIVE_FILES].sort())) {
    throw new Error(`archive manifest must contain exactly nine files: ${names.join(", ")}`);
  }
  for (const name of ARCHIVE_FILES) {
    const expected = manifest.files[name];
    if (!/^[a-f0-9]{64}$/.test(expected)) throw new Error(`invalid manifest sha256 for ${name}`);
    const actual = createHash("sha256").update(await readFile(join(dir, name))).digest("hex");
    if (actual !== expected) throw new Error(`archive sha256 mismatch for ${name}`);
  }
  return { run: manifest.run, verifiedFiles: ARCHIVE_FILES.length };
}
```

- [ ] **Step 4: 修正公共页面身份与游客路径**

公共页首屏增加：`归档 ID 01993dd36ff17102`、`对比组 LeNet-5 × MNIST 缩放复现`、`模型 SHA-256`、`镜像 digest`、`完成时间`。脚注明确：“运行标识是归档 ID；模型 SHA-256 是模型文件指纹，两者不是同一概念。” 隐藏“登录后运行自己的实验”CTA，保留论文页 1/6/11、预测样例和报告下载。

`apps/web/src/app/papers/page.tsx` 在静态模式只渲染：“公开归档可直接浏览；运行自己的实验需使用登录工作台”，并链接 `/examples/lenet-mnist.html`。动态模式继续挂载现有工作台。首页 CTA 改为“运行 LeNet-5 × MNIST 复现实验”，不再声称任意论文。

若只改 `report.md` 第 63 行身份说明，使用以下命令更新对应 manifest hash；不得手工猜 hash：

```bash
node -e 'const fs=require("fs"),c=require("crypto"),p="apps/web/public/examples/lenet/";const m=JSON.parse(fs.readFileSync(p+"manifest.json"));m.files["report.md"]=c.createHash("sha256").update(fs.readFileSync(p+"report.md")).digest("hex");fs.writeFileSync(p+"manifest.json",JSON.stringify(m,null,2)+"\n")'
```

- [ ] **Step 5: 运行定向与静态构建验证**

```bash
cd apps/web && node --test src/lib/artifact.test.mjs
pnpm lint
pnpm exec tsc --noEmit
pnpm build:static
node scripts/verify-artifact.mjs static
```

预期全部通过；verifier 输出 `verifiedFiles: 9`。

- [ ] **Step 6: 浏览器验证公开游客路径**

启动静态预览，使用无账号、无 Supabase session 的干净浏览器上下文访问 `/examples/lenet-mnist.html` 与 `/papers.html`。检查 Network：不得请求 `/auth/v1`、不得跳转登录；点击三个原文页码、切换预测样例、下载报告。截图与 HAR 保存在 `_bmad-output/acceptance/v2/g01/`，该目录只保留非敏感证据。

- [ ] **Step 7: 提交**

```bash
git add apps/web/src/app/examples/lenet-mnist/page.tsx apps/web/src/app/papers/page.tsx apps/web/src/app/page.tsx apps/web/scripts/verify-artifact.mjs apps/web/src/lib/artifact.test.mjs apps/web/public/examples/lenet/manifest.json apps/web/public/examples/lenet/report.md
git commit -m "fix: make the public archive independently verifiable"
```

---

### Task 2: OCR/不支持模型或数据集在任何 Runner 提交前失败

**Files:**
- Modify: `apps/agent/src/reproagent_agent/planning/engine.py`
- Modify: `apps/agent/src/reproagent_agent/routers/plans.py`
- Modify: `apps/api/src/reproagent_api/clients/agent.py`
- Modify: `apps/api/src/reproagent_api/workflow/nodes.py`
- Modify: `apps/api/src/reproagent_api/routers/papers.py`
- Test: `apps/agent/tests/test_support_gate.py`
- Test: `apps/api/tests/test_input_gates.py`

**Interfaces:**
- Consumes: `ParsedDocument.ocr_required_pages`、`ReproductionCard`、现有 `_guard_lenet_mnist`。
- Produces: `check_supported(document: ParsedDocument, card: ReproductionCard) -> SupportCheck`；`SupportCheck(supported: bool, code: "SUPPORTED" | "SCANNED_PDF" | "UNSUPPORTED_DATASET" | "UNSUPPORTED_MODEL", message: str)`；API client 的 `async def check_support(document: ParsedDocument, card: ReproductionCard) -> SupportCheck`。

- [ ] **Step 1: 写支持门禁失败测试**

```python
def test_scanned_document_never_reaches_planning():
    result = check_supported(ParsedDocument(ocr_required_pages=[2]), None)
    assert result.supported is False
    assert result.code == "SCANNED_PDF"

def test_non_mnist_card_has_stable_reason():
    card = model_validate(minimal_card(dataset="CIFAR-10"))
    with pytest.raises(UnsupportedPaperError, match="UNSUPPORTED_DATASET"):
        check_supported(ParsedDocument(ocr_required_pages=[]), card)

def test_lenet_mnist_is_supported():
    result = check_supported(ParsedDocument(ocr_required_pages=[]), minimal_card())
    assert result == SupportCheck(supported=True, code="SUPPORTED", message="LeNet-5 × MNIST")
```

API 测试使用记录型 Runner client，断言扫描 PDF、CIFAR card、非 LeNet card 三条路径的 `containers.create` 调用次数均为 0，工作流终态为 `failed`，错误 code 与 message 稳定。

- [ ] **Step 2: 运行测试确认失败**

```bash
uv run pytest apps/agent/tests/test_support_gate.py apps/api/tests/test_input_gates.py -v
```

预期：`check_supported` 未定义。

- [ ] **Step 3: 将现有 guard 提取为单一 support-check 源**

`check_supported` 先检查 `ocr_required_pages`。扫描页存在时返回 `SCANNED_PDF`，不做 LLM 提取。对文本 PDF，Card 为空表示尚未提取，不应判支持；工作流应在提取后再次调用。Card 存在时按顺序调用 dataset guard，再调用 architecture guard，并分别映射为 `UNSUPPORTED_DATASET`、`UNSUPPORTED_MODEL`。不得复制第二套字符串判断。

```python
@dataclass(frozen=True)
class SupportCheck:
    supported: bool
    code: str
    message: str


def check_supported(document: ParsedDocument, card: ReproductionCard) -> SupportCheck:
    if document.ocr_required_pages:
        return SupportCheck(False, "SCANNED_PDF", "扫描 PDF 需要 OCR，当前版本不支持")
    if card is None:
        raise ValueError("card is required after extraction")
    dataset = str(card.dataset.value or "").lower()
    if card.dataset.status is EvidenceStatus.MISSING or "mnist" not in dataset:
        return SupportCheck(False, "UNSUPPORTED_DATASET", "v1 仅支持 MNIST 数据集")
    arch = str(card.model_architecture.value or "").lower()
    method = str(card.method.value or "").lower()
    if "lenet" not in arch and "lenet" not in method:
        return SupportCheck(False, "UNSUPPORTED_MODEL", "v1 仅支持 LeNet-5 架构")
    return SupportCheck(True, "SUPPORTED", "LeNet-5 × MNIST")
```

在 Agent 增加 `POST /v1/papers/support-check`，请求为 `{document, card}`，响应为 `SupportCheck`；不支持时仍返回 HTTP 200 与 `supported=false`，以便工作流记录结构化失败。`check_supported` 抛出的 `ValueError` 仅在 card 缺失时出现，属于内部调用错误。

- [ ] **Step 4: 在解析与抽取节点设置硬门禁**

`extract_paper` 得到 document 后立即检查 `ocr_required_pages`；非空时设置 `error.code = "SCANNED_PDF"`、`error.message`、`support_check`，不调用 `extract_spec`。`build_reproduction_spec` 在 `extract_spec` 后、`ground_card` 前调用 support-check；不支持时写入稳定错误并直接返回，不生成 Plan/code/Run。两个节点都必须通过 `ctx.persist` 记录失败并让 graph 进入最终 persist。

`papers.py` 保留上传时的 PDF magic/size/hash/ownership 校验；不得根据文件名或标题猜测支持范围。上传动作本身可以创建 queued workflow，但支持失败后不得创建 execution Run 或 outbox Runner 意图。

- [ ] **Step 5: 运行定向测试**

```bash
uv run pytest apps/agent/tests/test_support_gate.py apps/api/tests/test_input_gates.py -v
```

预期通过，且 Runner mock 调用数为 0。

- [ ] **Step 6: 提交**

```bash
git add apps/agent/src/reproagent_agent/planning/engine.py apps/agent/src/reproagent_agent/routers/plans.py apps/api/src/reproagent_api/clients/agent.py apps/api/src/reproagent_api/workflow/nodes.py apps/api/src/reproagent_api/routers/papers.py apps/agent/tests/test_support_gate.py apps/api/tests/test_input_gates.py
git commit -m "fix: reject unsupported papers before execution"
```

---

### Task 3: 引文定位与字段语义支持分离

**Files:**
- Modify: `packages/schemas/src/reproagent_schemas/evidence.py`
- Modify: `packages/schemas/src/reproagent_schemas/__init__.py`（导出 `GroundingStatus`）
- Test: `packages/schemas/tests/test_card.py`
- Modify: `packages/paperparse/src/reproagent_paperparse/grounding.py`
- Test: `packages/paperparse/tests/test_grounding.py`

**Interfaces:**
- Consumes: `QuoteLocator.locate(quote, claimed_page)`、`EvidenceField`、`ReproductionCard`。
- Produces: `GroundingStatus`；字段 `grounding_status`、`candidate_quote`、`candidate_page`、`candidate_section`、`grounding_reason`；`ground_card(card: dict, document: ParsedDocument) -> dict` 保持原签名。

- [ ] **Step 1: 写 schema 与两个反例测试**

```python
def test_grounding_status_round_trip():
    field = EvidenceField(
        value="sgd",
        status=EvidenceStatus.INFERRED,
        grounding_status=GroundingStatus.LOCATED_UNSUPPORTED,
        candidate_quote="Layer C3 has 16 feature maps.",
        candidate_page=5,
        grounding_reason="引用说明 C3 层结构，不支持 optimizer=sgd",
    )
    assert EvidenceField.model_validate_json(field.model_dump_json()) == field

def test_rejected_candidate_is_not_accepted_evidence():
    field = EvidenceField(
        value="sgd",
        status=EvidenceStatus.INFERRED,
        grounding_status=GroundingStatus.LOCATED_UNSUPPORTED,
        candidate_quote="Layer C3 has 16 feature maps.",
        candidate_page=5,
    )
    assert field.source_page is None
    assert field.source_section is None
    assert field.evidence_quote is None
```

`grounding.py` 增加两个明确测试：

```python
def test_fabricated_quote_is_citation_not_found(document):
    card = {"optimizer": field("sgd", quote="We use a magical optimizer.", page=99)}
    result = ground_card(card, document)
    assert result["optimizer"]["grounding_status"] == "citation_not_found"
    assert result["optimizer"]["evidence_quote"] is None

def test_real_but_unrelated_quote_is_located_unsupported(document):
    card = {"optimizer": field("sgd", quote="Layer C3 has 16 feature maps.", page=99)}
    result = ground_card(card, document)
    assert result["optimizer"]["grounding_status"] == "located_unsupported"
    assert result["optimizer"]["source_page"] is None
    assert result["optimizer"]["candidate_page"] == 5
    assert result["optimizer"]["candidate_quote"] == "Layer C3 has 16 feature maps."
```

第三个正向测试继续使用第 5 页真实 learning-rate 引用，断言 `VERIFIED`、value 不变、page/quote 保留。将 `test_llm_page_claim_overridden` 改为上述 negative expectation；删除或修正把 C3 引用配给 optimizer 却期望 grounded 的旧 fixture。

- [ ] **Step 2: 运行测试确认失败**

```bash
uv run pytest packages/schemas/tests/test_card.py packages/paperparse/tests/test_grounding.py -v
```

预期：schema 拒绝未知 grounding 字段，定位器仍把 C3 引用错误标为 paper evidence。

- [ ] **Step 3: 增加正交 grounding 状态**

`EvidenceStatus` 保持既有语义，不把 `located_unsupported` 塞入该枚举。新增：

```python
class GroundingStatus(StrEnum):
    NOT_CHECKED = "not_checked"
    VERIFIED = "verified"
    CITATION_NOT_FOUND = "citation_not_found"
    LOCATED_UNSUPPORTED = "located_unsupported"
```

`EvidenceField` 默认 `NOT_CHECKED`，新增候选字段。校验规则：

1. `VERIFIED` 要求 `evidence_quote`、`source_page` 存在，且 status 为 `PAPER_EXPLICIT` 或 `PAPER_DESCRIBED`。
2. `CITATION_NOT_FOUND`/`LOCATED_UNSUPPORTED` 要求 accepted `evidence_quote`、`source_page`、`source_section` 为空，status 为 `INFERRED` 或 `MISSING`。允许 `human_confirmed=True`，因为它只表示人确认了字段值，不表示引用语义已验证。
3. `NOT_CHECKED` 不得同时携带 verified accepted citation；`MISSING` 不得携带 value、accepted citation 或 candidate citation。
4. `candidate_quote`、`candidate_page`、`candidate_section` 只用于审核上下文，不参与 paper evidence 判断。
5. `grounding_reason` 对两种拒绝状态必填；人工确认不得把拒绝状态升级为 `VERIFIED`。

- [ ] **Step 4: 将 QuoteLocator 包装为保守语义判定**

定位层仍只返回 page/section。支持层按字段类型检查有限、明确的语义条件，不做开放式 LLM 自证：

- dataset/model/method/architecture：引用必须出现对应实体词，且不得只出现层名、通道数等结构描述。
- optimizer：引用必须出现 optimizer 名称或“optimizer”附近的同名实体。
- learning_rate：引用必须出现 learning rate 或 LR 上下文，并能解析相同数量级/明确公式；无法确定数值时不判 VERIFIED。
- loss_function：引用必须出现 loss/objective/cross-entropy 等函数上下文。
- batch_size/epochs：引用必须出现 batch/epoch 语境和对应数值关系。
- metric/result：引用必须出现 metric 名称和数值/比较关系。
- 不能确定时返回 `LOCATED_UNSUPPORTED`，理由写明缺失的语义条件；不得用“字符串存在”代替支持判断。

定位不到时：

```python
return replace(
    field,
    status=EvidenceStatus.INFERRED,
    grounding_status=GroundingStatus.CITATION_NOT_FOUND,
    source_page=None,
    source_section=None,
    evidence_quote=None,
    candidate_quote=quote.strip() or None,
    candidate_page=claimed_page,
    grounding_reason="引用文本无法在论文中定位",
    confidence=min(field.confidence, 0.4),
    human_confirmed=False,
), False
```

定位到但不支持时同样清空 accepted citation，把实际定位页/章节与原文保存到 candidate 字段，`grounding_status=LOCATED_UNSUPPORTED`。定位且支持时才设为 `VERIFIED` 并保留 accepted metadata。`ground_card` 对两种拒绝状态都向 `missing_information` 添加可读说明，注明“候选引用可审核但未作为论文证据”。

- [ ] **Step 5: 运行 schema 与 grounding 回归**

```bash
uv run pytest packages/schemas/tests/test_card.py packages/paperparse/tests/test_grounding.py -v
```

预期通过；原有正确 learning-rate 与 MNIST error-rate fixture 仍为 VERIFIED。

- [ ] **Step 6: 提交**

```bash
git add packages/schemas/src/reproagent_schemas/evidence.py packages/schemas/src/reproagent_schemas/__init__.py packages/schemas/tests/test_card.py packages/paperparse/src/reproagent_paperparse/grounding.py packages/paperparse/tests/test_grounding.py
git commit -m "fix: distinguish citation location from semantic support"
```

---

### Task 4: Card 编辑撤销旧引用并保留拒绝候选

**Files:**
- Modify: `packages/schemas/src/reproagent_schemas/common.py`
- Modify: `apps/api/src/reproagent_api/services/card_edits.py`
- Test: `apps/api/tests/test_card_edits.py`
- Test: `packages/schemas/tests/test_card.py`

**Interfaces:**
- Consumes: Task 3 的 `GroundingStatus` 与 candidate 字段、现有 `CardEditRequest`、`ReviewDecision`。
- Produces: `apply_edits(card, request, *, confirmed_by=ConfirmationSource.HUMAN, actor=None) -> ReproductionCard`；每个实际编辑产生 `grounding_reason` 与 `previous_evidence` 审核上下文。

- [ ] **Step 1: 写旧引用失效测试**

```python
def test_changing_paper_value_revokes_old_citation():
    card = grounded_optimizer_card(value="sgd", quote="We use SGD.", page=5)
    request = CardEditRequest(base_version=1, edits=[
        FieldEdit(field_path="optimizer", value="adam", human_confirmed=True)
    ])
    result = apply_edits(card, request)
    assert result.optimizer.value == "adam"
    assert result.optimizer.status == EvidenceStatus.INFERRED
    assert result.optimizer.grounding_status == GroundingStatus.LOCATED_UNSUPPORTED
    assert result.optimizer.evidence_quote is None
    assert result.optimizer.source_page is None
    assert result.optimizer.candidate_quote == "We use SGD."
    assert result.optimizer.candidate_page == 5
    assert result.optimizer.human_confirmed is True
```

增加同值测试：`sgd -> sgd` 且 `human_confirmed=True` 保留原 accepted quote/page/VERIFIED。增加 negative grounding 测试：原本 `LOCATED_UNSUPPORTED` 的字段改成新值后，旧 rejected candidate 保留，新字段不会升级为 VERIFIED。把现有“改为 adam 后 quote 仍非空”的断言反转。

- [ ] **Step 2: 运行测试确认失败**

```bash
uv run pytest apps/api/tests/test_card_edits.py -v
```

预期：当前 scalar 分支仍保留旧 quote/page，或新 grounding 字段不存在。

- [ ] **Step 3: 在 schema 审核记录中显式增加字段**

`ReviewDecision` 增加：

```python
grounding_reason: str | None = None
previous_evidence: dict[str, Any] | None = None
```

不得依赖 `extra="allow"`。`previous_evidence` 只保存旧 status/grounding_status/quote/page/section/value，不保存宿主信息。`apply_edits` 仍使用 `model_dump` 复制，不修改传入 card。

- [ ] **Step 4: 修正 scalar 编辑分支**

只有 `edit.value == old_value` 时才保留既有 accepted citation，并按现有规则更新 human confirmation。值不同时：

1. 将旧 accepted quote/page/section 复制到 `candidate_*`；若已有 rejected candidate，则保留能解释本次值变化的旧 accepted 证据，不静默丢失。
2. 清空 accepted quote/page/section。
3. status 设为 `INFERRED`，除非新值为 `None`，此时设为 `MISSING` 并清空 value/candidate。
4. grounding 设为 `LOCATED_UNSUPPORTED`，reason 为“字段值已改变，原引用不能作为新值的论文证据”。
5. `human_confirmed` 按 edit 设置；人工确认不等于语义 grounding 已验证。
6. 将旧证据摘要写入本次 `ReviewDecision.previous_evidence`，并写 `grounding_reason`。

```python
old_evidence = {
    "status": field["status"],
    "grounding_status": field.get("grounding_status", "not_checked"),
    "value": field.get("value"),
    "evidence_quote": field.get("evidence_quote"),
    "source_page": field.get("source_page"),
    "source_section": field.get("source_section"),
}
if edit.value != old_value:
    had_accepted_citation = bool(old_evidence["evidence_quote"])
    field.update(
        value=edit.value,
        status=EvidenceStatus.MISSING.value if edit.value is None else EvidenceStatus.INFERRED.value,
        grounding_status=(
            GroundingStatus.NOT_CHECKED.value
            if edit.value is None or not had_accepted_citation
            else GroundingStatus.LOCATED_UNSUPPORTED.value
        ),
        evidence_quote=None,
        source_page=None,
        source_section=None,
        candidate_quote=old_evidence["evidence_quote"] if edit.value is not None else None,
        candidate_page=old_evidence["source_page"] if edit.value is not None else None,
        candidate_section=old_evidence["source_section"] if edit.value is not None else None,
        grounding_reason=(
            "字段值已改变，原引用不能作为新值的论文证据"
            if edit.value is not None and had_accepted_citation
            else "旧字段没有可撤销的已接受引用"
            if edit.value is not None else None
        ),
        human_confirmed=edit.human_confirmed,
    )
```

若字段原来没有 accepted citation，则不生成无意义 candidate；新值仍为 `INFERRED/NOT_CHECKED`，审核记录写明“旧字段无可撤销引用”。AI-assisted 编辑仍只能保留 inferred value；不得把人工 grounding 状态改成 VERIFIED。

- [ ] **Step 5: 运行编辑与 schema 回归**

```bash
uv run pytest apps/api/tests/test_card_edits.py packages/schemas/tests/test_card.py -v
```

- [ ] **Step 6: 提交**

```bash
git add packages/schemas/src/reproagent_schemas/common.py packages/schemas/tests/test_card.py apps/api/src/reproagent_api/services/card_edits.py apps/api/tests/test_card_edits.py
git commit -m "fix: revoke stale citations when paper values change"
```

---

### Task 5: 原子 latest-plan 授权、approval readiness 与幂等 Run 创建

**Files:**
- Create: `infra/supabase/migrations/20261126091000_run_authorization.sql`
- Modify: `apps/api/src/reproagent_api/routers/runs.py`
- Modify: `apps/api/src/reproagent_api/services/runs.py`
- Test: `tests/integration/test_run_authorization.py`
- Test: `apps/api/tests/test_runs.py`

**Interfaces:**
- Consumes: `ExperimentPlan.approval_ready(actor)` 的规则、`create_execution_run` 既有原子 Run/outbox 插入、`request_fingerprint`。
- Produces: `create_execution_run(p_experiment_id, p_plan_id, p_plan_version, p_actor_id, p_idempotency_key, p_request_fingerprint)`；返回既有 Run 或新建 Run；数据库是最终授权边界。

- [ ] **Step 1: 写授权与幂等失败测试**

至少包含：

1. 旧 Plan 已批准、最新 Plan 未批准：HTTP 409 `STALE_PLAN_APPROVAL`，执行 Run/outbox 均不增加。
2. 最新 Plan 未批准：409 `PLAN_NOT_APPROVED`。
3. 最新 Plan 有关键未确认假设：409 `PLAN_NOT_READY`。
4. target metric 不在支持集合：409 `PLAN_NOT_READY`。
5. delegated Plan 的 actor 不等于 `delegated_by`：409 `DELEGATION_ACTOR_MISMATCH`。
6. 已有 queued/running/dispatching Run：409 `ACTIVE_RUN_EXISTS`。
7. 同一 experiment + actor + `Idempotency-Key` + fingerprint 重试：返回同一 run_id，只允许一个 outbox row。
8. 同一 key 不同 fingerprint：409 `IDEMPOTENCY_CONFLICT`。
9. 并发两个不同 key 同时创建：只有一个成功，另一个 `ACTIVE_RUN_EXISTS`。
10. Python `approval_ready` 与 SQL 对同一组 routine/critical/info 假设结果一致。

```python
def test_old_approval_cannot_authorize_newer_plan(db, actor, experiment):
    old = approve_plan(experiment, version=1)
    latest = create_plan(experiment, version=2, approved_at=None)
    with pytest.raises(RpcError) as exc:
        create_execution_run(experiment.id, latest.id, latest.version, actor.id, "key-1", fingerprint(latest))
    assert exc.value.code == "STALE_PLAN_APPROVAL"
    assert count_runs(experiment.id) == 0

def test_idempotent_retry_returns_same_run(db, actor, experiment, plan):
    first = create_execution_run(experiment.id, plan.id, plan.version, actor.id, "same-key", "same-fingerprint")
    second = create_execution_run(experiment.id, plan.id, plan.version, actor.id, "same-key", "same-fingerprint")
    assert first.run_id == second.run_id
    assert count_outbox(first.run_id) == 1
```

- [ ] **Step 2: 运行测试确认失败**

```bash
uv run pytest tests/integration/test_run_authorization.py -m integration -v
uv run pytest apps/api/tests/test_runs.py -v
```

预期：旧 RPC 不检查 latest/approval/idempotency，测试失败。

- [ ] **Step 3: 新增幂等表并替换 RPC**

迁移新增 `execution_run_idempotency`：

```sql
create table public.execution_run_idempotency (
  experiment_id uuid not null references public.experiments(id) on delete cascade,
  actor_id uuid not null references auth.users(id) on delete cascade,
  idempotency_key text not null,
  request_fingerprint text not null,
  run_id uuid not null references public.execution_runs(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (experiment_id, actor_id, idempotency_key)
);

alter table public.execution_run_idempotency enable row level security;
revoke all on public.execution_run_idempotency from anon, authenticated;
grant all on public.execution_run_idempotency to service_role;
```

RPC 在单个 PL/pgSQL 调用中按以下顺序加锁/校验：

1. 校验 actor 是 experiment owner；失败 `FORBIDDEN`。
2. 在同一 experiment 行锁内查询 `max(version)`；传入 plan 必须是对应 experiment 的最大版本，否则 `STALE_PLAN_APPROVAL`。
3. 查询该 Plan 的 `approved_at` 与 `config_json`；未批准 `PLAN_NOT_APPROVED`。delegated actor 从 `config_json.delegated_by` 读取，不依赖不存在的 `approved_by` 列。
4. 在 SQL 中重放 approval readiness：target metric 属于 `accuracy/error_rate/test_loss` 的规范化集合；非 delegated 模式要求不存在 `requires_confirmation=true AND human_confirmed=false AND risk_tier='critical'` 的 assumption；delegated 模式要求 delegated_at/delegated_by 存在且 actor 匹配，并对所有非 info 的 required assumption 要求 `human_confirmed=true OR confirmed_by='AUTO'`。
5. 查询已有 queued/dispatching/running Run；存在则 `ACTIVE_RUN_EXISTS`。
6. 查询幂等记录；fingerprint 相同返回已有 run_id；不同则 `IDEMPOTENCY_CONFLICT`。
7. 插入 Run、`job_outbox`、experiment status、幂等记录。任何一步失败整体回滚。

幂等检查必须在 active-run 检查之前，以便已完成 Run 的重复请求返回原结果；若原 Run 仍 active，也返回原 run_id，不重复创建。SQL 使用 `for update` 锁 experiment 行，保证并发 active-run 唯一性。迁移增加 `experiment_plans_serialize_insert` BEFORE INSERT 触发器，在插入新 Plan 前对同一 experiment 行执行 `SELECT 1 ... FOR UPDATE`，使 Plan 插入与 Run 授权使用同一把锁。迁移还必须 `drop function public.create_execution_run(uuid, uuid, integer)`，删除旧三参数旁路，再只向 service_role 授予六参数 RPC。增加部分唯一索引仅用于防御意外直接写入：

```sql
create unique index execution_runs_one_active_per_experiment
on public.execution_runs(experiment_id)
where status in ('queued', 'dispatching', 'running');
```

创建索引前先查询重复 active Run；若存在，迁移必须报错并保留原数据，由操作者按真实终态逐条修复，不得自动删除或猜测状态。

- [ ] **Step 4: Route 使用结构化错误与必需幂等键**

`POST /v1/experiments/{experiment_id}/runs` 要求 `Idempotency-Key`，长度 8–128，只允许字母、数字、`:`、`-`、`_`。缺失返回 400 `IDEMPOTENCY_KEY_REQUIRED`。Python `load_execution_plan` 保留为快速失败与友好错误，但 RPC 失败时以数据库错误码为准。新增 `run_creation_fingerprint(experiment_id: UUID, plan_id: UUID, plan_version: int) -> str`，计算 `sha256(f"{experiment_id}:{plan_id}:{plan_version}")`；Plan config 在该版本内不可变，因此它唯一标识创建意图，不包含尚未生成的 code 或 Runner request_id。

错误响应统一：

```json
{"detail": {"code": "STALE_PLAN_APPROVAL", "message": "只有最新且已批准的实验计划可以运行"}}
```

- [ ] **Step 5: 运行授权、路由与并发验证**

```bash
uv run pytest tests/integration/test_run_authorization.py -m integration -v
uv run pytest apps/api/tests/test_runs.py apps/api/tests/test_run_lifecycle.py -v
```

- [ ] **Step 6: 提交**

```bash
git add infra/supabase/migrations/20261126091000_run_authorization.sql apps/api/src/reproagent_api/routers/runs.py apps/api/src/reproagent_api/services/runs.py tests/integration/test_run_authorization.py apps/api/tests/test_runs.py
git commit -m "fix: authorize runs atomically against the latest plan"
```

---

### Task 6: 终态真相、全阶段工作流取消与稳定报告错误码

**Files:**
- Modify: `apps/api/src/reproagent_api/workflow/nodes.py`
- Modify: `apps/api/src/reproagent_api/workflow/graph.py`
- Modify: `apps/api/src/reproagent_api/worker.py`
- Modify: `apps/api/src/reproagent_api/routers/runs.py`
- Modify: `apps/api/src/reproagent_api/routers/workflows.py`
- Modify: `apps/web/src/lib/api.ts`
- Modify: `apps/web/src/lib/types.ts`
- Modify: `apps/web/src/app/experiments/RunPanel.tsx`
- Modify: `apps/web/src/app/experiments/ReportPanel.tsx`
- Modify: `apps/web/src/components/WorkflowStepper.tsx`
- Test: `apps/api/tests/test_run_lifecycle.py`
- Test: `apps/api/tests/test_workflow_cancellation.py`
- Test: `apps/web/src/lib/api.test.mjs`

**Interfaces:**
- Consumes: `RunResult.status`、`TERMINAL_STATUSES`、现有 Runner cancel、现有 report 404。
- Produces: `ApiError(status, code)`；`POST /v1/workflows/{workflow_id}/cancel`；`REPORT_UNAVAILABLE` 与 `REPORT_GENERATION_FAILED`。

- [ ] **Step 1: 写终态与取消失败测试**

```python
@pytest.mark.parametrize("run_status", [RunStatus.FAILED, RunStatus.TIMEOUT])
def test_persist_results_never_completes_failed_run(run_status):
    state = {"execution_result": RunResult(run_id=run_id, status=run_status)}
    result = asyncio.run(persist_results(state, ctx))
    assert result["workflow_status"] == WorkflowStatus.FAILED
    assert result["error"]["code"] == run_status.value.upper()

def test_worker_recovery_preserves_timeout():
    recovered = recover_execution_run(admin, run_id)
    assert recovered.status == RunStatus.TIMEOUT
```

取消测试覆盖 awaiting_spec_review、awaiting_plan_approval、codegen 后、Runner accepted 后、结果即将写入前五种时点；每个时点重启 Registry/worker 后仍为 `CANCELLED`，不生成 succeeded result。Web 测试断言 `ApiError.code` 可从结构化 detail 读取，字符串 detail 仍得到 `UNKNOWN_ERROR`，中文文案不参与控制流。

- [ ] **Step 2: 运行测试确认失败**

```bash
uv run pytest apps/api/tests/test_run_lifecycle.py apps/api/tests/test_workflow_cancellation.py -v
cd apps/web && node --test src/lib/api.test.mjs
```

预期：`persist_results` 当前把无单独 error 的 FAILED/TIMEOUT 变成 completed；worker 随后映射为 succeeded。

- [ ] **Step 3: 修正 workflow 终态判定**

`persist_results` 先判断取消，再判断 Run 终态，最后才判断 pipeline error：

```python
result = state.get("execution_result")
if result is not None and result.status is RunStatus.CANCELLED:
    status = WorkflowStatus.CANCELLED
elif result is not None and result.status in (RunStatus.FAILED, RunStatus.TIMEOUT):
    status = WorkflowStatus.FAILED
    if not state.get("error"):
        state["error"] = {
            "code": ErrorCategory.TIMEOUT.value if result.status is RunStatus.TIMEOUT else "EXECUTION_FAILED",
            "message": result.error or "执行失败",
        }
elif state.get("error") or state.get("validation_ok") is False:
    status = WorkflowStatus.FAILED
else:
    status = WorkflowStatus.COMPLETED
```

Run 保持自己的 `FAILED` 或 `TIMEOUT`；workflow 为 `FAILED`，error code 分别为 `EXECUTION_FAILED`/`TIMEOUT`。`worker.py` 恢复时读取 execution_runs 已有终态；只有数据库明确记录 `succeeded` 才写 succeeded。unknown 保持 failed，禁止由 workflow completed 反推 success。

- [ ] **Step 4: 增加全阶段 workflow cancel**

在 graph 中把所有非终态节点连接到 `cancel_workflow`，条件为 persisted cancellation flag；`cancel_workflow` 调用 Runner cancel（若已有 run_id），写入 workflow `CANCELLED`，保留已有 result，不生成报告。节点边界检查 cancel flag；长轮询继续使用短超时，不在一次阻塞等待中错过取消。

`POST /v1/workflows/{workflow_id}/cancel` 校验 ownership，幂等返回当前终态。若 workflow 已 completed/failed/cancelled，不改变原状态。取消意图在返回前持久化。worker 的 resume guard 只允许 queued/awaiting/codegen/executing 的未取消工作流继续。

- [ ] **Step 5: 前端使用稳定错误码与取消入口**

```ts
export class ApiError extends Error {
  constructor(message: string, public readonly status: number, public readonly code: string) {
    super(message);
    this.name = "ApiError";
  }
}
```

`apiFetch` 解析 `{detail:{code,message}}`；字符串 detail 映射为 `UNKNOWN_ERROR`；无 detail 使用 HTTP status 文本。`ReportPanel` 仅按 `REPORT_UNAVAILABLE`/`REPORT_GENERATION_FAILED` 分支，不再 `includes("尚未生成")`。

`RunPanel` 在 active Run 显示“取消运行”；没有 active Run 且 workflow 非终态时显示“停止工作流”，调用新 endpoint。`WorkflowStepper.ORDER` 增加 `cancelled`，terminal 样式与“已取消”文案独立于 failed/completed。

- [ ] **Step 6: 运行回归**

```bash
uv run pytest apps/api/tests/test_run_lifecycle.py apps/api/tests/test_workflow_cancellation.py -v
cd apps/web && node --test src/lib/api.test.mjs
pnpm lint && pnpm exec tsc --noEmit
```

- [ ] **Step 7: 提交**

```bash
git add apps/api/src/reproagent_api/workflow/nodes.py apps/api/src/reproagent_api/workflow/graph.py apps/api/src/reproagent_api/worker.py apps/api/src/reproagent_api/routers/runs.py apps/api/src/reproagent_api/routers/workflows.py apps/api/tests/test_run_lifecycle.py apps/api/tests/test_workflow_cancellation.py apps/web/src/lib/api.ts apps/web/src/lib/types.ts apps/web/src/app/experiments/RunPanel.tsx apps/web/src/app/experiments/ReportPanel.tsx apps/web/src/components/WorkflowStepper.tsx apps/web/src/lib/api.test.mjs
git commit -m "fix: preserve terminal truth and cancellable workflow state"
```

---

### Task 7: 追加式 execution attempt 与 artifact 历史

**Files:**
- Create: `infra/supabase/migrations/20261126090000_attempt_history.sql`
- Modify: `apps/api/src/reproagent_api/services/runs.py`
- Modify: `apps/api/src/reproagent_api/workflow/nodes.py`
- Modify: `packages/schemas/src/reproagent_schemas/execution.py`
- Test: `tests/integration/test_attempt_history.py`
- Test: `apps/api/tests/test_run_lifecycle.py`

**Interfaces:**
- Consumes: `execution_runs`、`generated_files`、既有 `mark_attempt_running`、`async_persist_result`。
- Produces: `execution_attempts`、`execution_attempt_files`；`pin_attempt_files(admin, run_id, attempt, file_ids)`；`list_attempts(admin, run_id)`。

- [ ] **Step 1: 写历史绑定失败测试**

```python
def test_second_repair_does_not_erase_first_attempt_files(db, run):
    first_files = pin_attempt_files(db, run.id, 1, [file_a.id])
    second_files = pin_attempt_files(db, run.id, 2, [file_b.id])
    assert files_for_attempt(db, run.id, 1) == first_files
    assert files_for_attempt(db, run.id, 2) == second_files

def test_report_artifact_query_is_scoped_to_attempt(db, run):
    insert_artifact(db, run.id, attempt=1, path="metrics.json")
    insert_artifact(db, run.id, attempt=2, path="metrics.json")
    assert [a.path for a in artifacts_for_attempt(db, run.id, 2)] == ["metrics.json"]
```

增加唯一约束测试：同 Run 同 attempt 重复 pin 要么幂等返回，要么以唯一约束失败；不允许出现两套冲突 file binding。

- [ ] **Step 2: 运行测试确认失败**

```bash
uv run pytest tests/integration/test_attempt_history.py -m integration -v
```

预期：attempt 表不存在，现有 `pin_run_files` 在第二次修复时删除第一次绑定。

- [ ] **Step 3: 新增 attempt 历史迁移**

```sql
create table public.execution_attempts (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null references public.execution_runs(id) on delete cascade,
  attempt integer not null check (attempt > 0),
  plan_id uuid references public.experiment_plans(id),
  plan_version integer not null check (plan_version > 0),
  code_version integer not null check (code_version >= 0),
  status text not null check (status in ('queued', 'dispatching', 'running', 'succeeded', 'failed', 'timeout', 'cancelled')),
  runner_request_id uuid,
  runner_run_id text,
  dispatch_started_at timestamptz,
  runner_accepted_at timestamptz,
  finished_at timestamptz,
  timing_json jsonb not null default '{}'::jsonb,
  error_code text,
  error_message text,
  created_at timestamptz not null default now(),
  unique (run_id, attempt)
);

create table public.execution_attempt_files (
  run_id uuid not null references public.execution_runs(id) on delete cascade,
  attempt integer not null,
  generated_file_id uuid not null references public.generated_files(id),
  primary key (run_id, attempt, generated_file_id),
  foreign key (run_id, attempt) references public.execution_attempts(run_id, attempt) on delete cascade
);
```

为 `execution_artifacts` 增加可空 `attempt integer`，与 `(run_id, attempt)` 建立约束；旧数据 attempt 为 NULL，只在没有历史 attempt 时允许 legacy fallback。增加 `(run_id, attempt, status)`、`(run_id, attempt, created_at)` 索引。禁止 update/delete attempt 与 attempt-file 的应用角色权限；仅 Run/project 级联删除可移除历史。

- [ ] **Step 4: 切换 pin 与持久化路径**

保留 `execution_run_files` 作为 final attempt 投影，但新增 `pin_attempt_files` 先以 `on conflict do nothing` 插入 attempt-file。`pin_run_files` 改为接收 1-based attempt，并在同一事务中删除该 Run 的最终投影后插入本次 file ids；不得删除其他 attempt 的历史。

数据库 `execution_attempts.attempt` 使用 1-based 编号，映射为现有 `execution_runs.repair_attempt + 1`。`mark_attempt_running` 与 `async_persist_result` 继续接收现有 0-based `repair_attempt`，在边界处转换为 `attempt = repair_attempt + 1`；Runner request identity 继续使用现有 `execution_request_id(run_id, repair_attempt)`，避免改变既有幂等身份。新 artifact 路径统一为 `{run_id}/attempt-{attempt}/...`（1-based）；迁移把旧 `attempt-0` 路径记录绑定到 attempt=1，读取旧数据时仍使用 `storage_path` 原值，不重命名文件。

`mark_attempt_running` 创建或验证 attempt 行，并拒绝终态 attempt 被普通后续 attempt 覆盖；只有显式 repair/OOM 能创建更大 attempt。在 RunResult 增加可选 `attempt`，Runner 本身不需要理解数据库 attempt；API 在 dispatch/persist 时绑定 1-based 值。现有 `request_id` 继续作为 Runner idempotency identity。

- [ ] **Step 5: 回填并验证历史**

迁移对已有非终态/终态 Run 生成 attempt=1，plan/code 取 Run 当前值，file binding 取现有 `execution_run_files`，artifact 无 attempt 的旧记录绑定 attempt=1；已有 report 在 Task 8 回填 version=1。对 plan_id 缺失的 legacy failed Run 允许 attempt 的 plan_id 为 NULL，并放宽该列可空；新 Run 必须非空。

```bash
uv run pytest tests/integration/test_attempt_history.py -m integration -v
uv run pytest apps/api/tests/test_run_lifecycle.py -v
```

- [ ] **Step 6: 提交**

```bash
git add infra/supabase/migrations/20261126090000_attempt_history.sql apps/api/src/reproagent_api/services/runs.py apps/api/src/reproagent_api/workflow/nodes.py packages/schemas/src/reproagent_schemas/execution.py tests/integration/test_attempt_history.py apps/api/tests/test_run_lifecycle.py
git commit -m "feat: preserve append-only execution attempt history"
```

---

### Task 8: 不可变 report version 与 final-attempt 精确引用

**Files:**
- Create: `infra/supabase/migrations/20261126092000_report_versions.sql`
- Modify: `packages/schemas/src/reproagent_schemas/report.py`
- Modify: `apps/api/src/reproagent_api/services/reports.py`
- Modify: `apps/api/src/reproagent_api/routers/runs.py`
- Modify: `apps/api/src/reproagent_api/workflow/nodes.py`
- Modify: `apps/web/src/lib/types.ts`
- Modify: `apps/web/src/app/experiments/ReportPanel.tsx`
- Test: `tests/integration/test_attempt_history.py`
- Test: `apps/agent/tests/test_evaluation.py`
- Test: `apps/api/tests/test_reports.py`

**Interfaces:**
- Consumes: Task 7 的 `execution_attempts`、`execution_attempt_files`、artifact attempt。
- Produces: `append_report_version(admin, run_id, report_json, markdown) -> ReportVersion`；`GET /v1/runs/{run_id}/report?version=N` 默认最新；`ReportReferences.workflow_id/execution_attempt/execution_request_id/runner_run_id`。

- [ ] **Step 1: 写 final-attempt 与版本失败测试**

```python
def test_evaluation_uses_only_final_attempt(db, run):
    create_attempt(db, run, attempt=1, metrics_value=0.10)
    create_attempt(db, run, attempt=2, metrics_value=0.90)
    request = build_evaluate_request(db, run.id)
    assert request.metrics["metric_value"] == 0.90
    assert request.generated_files == files_for_attempt(db, run.id, 2)
    assert request.plan_id == run.final_plan_id

def test_report_versions_append_and_latest_is_default(db, run):
    first = append_report_version(db, run.id, report_v1, md_v1)
    second = append_report_version(db, run.id, report_v2, md_v2)
    assert first.version == 1 and second.version == 2
    assert get_report(db, run.id).version == 2
    assert get_report(db, run.id, version=1).markdown == md_v1
    with pytest.raises(ImmutableReportError):
        update_report(db, second.id, markdown="tampered")
```

增加 OOM 场景：attempt 1 plan=原 batch，attempt 2 plan=OOM 新 batch；报告 references 必须指向 attempt 2 的 plan_id/plan_version/code_hash/generated_file_ids，不能读取 attempt 1 artifact。

- [ ] **Step 2: 运行测试确认失败**

```bash
uv run pytest tests/integration/test_attempt_history.py apps/api/tests/test_reports.py -m integration -v
uv run pytest apps/agent/tests/test_evaluation.py -v
```

预期：报告仍按 Run 全量 artifact 读取并原地 update。

- [ ] **Step 3: 迁移 report 为版本化历史**

删除 `reproduction_reports.run_id` 单列 unique，增加：

```sql
alter table public.reproduction_reports add column version integer not null default 1;
alter table public.reproduction_reports add column attempt integer;
alter table public.reproduction_reports add column generation_ms numeric(12,3);
alter table public.reproduction_reports add column content_sha256 text;
create unique index reproduction_reports_run_version on public.reproduction_reports(run_id, version);
create unique index reproduction_reports_content_idempotent on public.reproduction_reports(run_id, attempt, content_sha256) where attempt is not null;
create index reproduction_reports_run_latest on public.reproduction_reports(run_id, version desc);
```

现有行回填 version=1，并使用 `encode(digest(report_json::text || markdown, 'sha256'), 'hex')` 回填 content_sha256，随后执行 `alter column content_sha256 set not null`。应用角色只允许 insert/select，不允许 update/delete。新增 RPC 在锁 Run 行后计算 `max(version)+1`，以 `(run_id, attempt, content_sha256)` 检查重复内容，插入并返回 id/version/attempt/generation_ms。报告内容仍可包含既有 `report_json`，version 是 API 层元数据，不强制改写评估器内部结构。

- [ ] **Step 4: 按 final attempt 构造评估输入**

`build_evaluate_request` 选择 `max(attempt)`。若 attempt 存在：

- plan/code 从 attempt 对应版本读取；
- file ids 从 `execution_attempt_files` 读取；
- artifacts 从 `execution_artifacts WHERE run_id=? AND attempt=?` 读取；
- metrics 只读取该 attempt 的 metrics artifact；
- references 使用 attempt 的 runner_request_id/runner_run_id。

若失败发生在 attempt 创建前，允许使用 Run 当前 Plan/code 与 legacy artifact，并将 `execution_attempt=None`，不得伪装成 attempt 1。`ReportReferences` 增加：

```python
workflow_id: UUID | None = None
execution_attempt: int | None = None
execution_request_id: UUID | None = None
runner_run_id: str | None = None
```

- [ ] **Step 5: 报告节点追加版本并计时**

`evaluate_result` 记录确定性 evaluator 调用耗时，写入 state `report_generation_seconds`。`generate_report` 调用 `append_report_version`，不再 update。`generate_and_store_report` 用于手动重新生成时也追加新版本，并在报告中保留相同 execution attempt。重复请求同一 workflow 重放不得创建相同内容的新版本；RPC 以 `(run_id, attempt, report_json, markdown)` 内容 hash 做幂等保护，内容相同返回已有版本。

报告 GET 默认最新；`version` 非正整数返回 400 `INVALID_REPORT_VERSION`；版本不存在返回 404 `REPORT_VERSION_NOT_FOUND`。无报告返回 404 `REPORT_UNAVAILABLE`；已确认生成失败返回 409 `REPORT_GENERATION_FAILED`。

- [ ] **Step 6: 前端显示版本与最终尝试**

`RunReport` 增加 `id/version/execution_attempt/generated_at`；`ReportReferences` 同步增加 workflow/request/runner 字段。ReportPanel 标题显示“报告 vN · 执行尝试 N”，历史版本可通过版本选择器请求。下载文件名使用 `report-run-{run_id}-v{version}.md`，内容与当前显示版本一致。

- [ ] **Step 7: 运行报告与评估回归**

```bash
uv run pytest tests/integration/test_attempt_history.py apps/api/tests/test_reports.py -m integration -v
uv run pytest apps/agent/tests/test_evaluation.py -v
cd apps/web && pnpm exec tsc --noEmit
```

预期评估器仍不调用 LLM，六种 FinalStatus 全部通过。

- [ ] **Step 8: 提交**

```bash
git add infra/supabase/migrations/20261126092000_report_versions.sql packages/schemas/src/reproagent_schemas/report.py apps/api/src/reproagent_api/services/reports.py apps/api/src/reproagent_api/routers/runs.py apps/api/src/reproagent_api/workflow/nodes.py apps/web/src/lib/types.ts apps/web/src/app/experiments/ReportPanel.tsx tests/integration/test_attempt_history.py apps/api/tests/test_reports.py apps/agent/tests/test_evaluation.py
git commit -m "feat: version reports against the final execution attempt"
```


---

### Task 9: 恢复、安全与 ownership 负向矩阵

**Files:**
- Create: `tests/integration/test_negative_matrix.py`
- Modify: `tests/integration/test_workflow_e2e.py`
- Modify: `apps/api/tests/test_run_lifecycle.py`
- Modify: `scripts/check_integration.sh`
- Create: `apps/runner/tests/test_sandbox.py`

**Interfaces:**
- Consumes: Task 5–8 的授权、取消、attempt、report version。
- Produces: 可重复的 G-03/G-04 集成矩阵与两账号 ownership 结果。

- [ ] **Step 1: 写负向矩阵测试**

```python
@pytest.mark.parametrize("case, expected_run, expected_workflow", [
    ("unrecoverable_exit", RunStatus.FAILED, WorkflowStatus.FAILED),
    ("hard_timeout", RunStatus.TIMEOUT, WorkflowStatus.FAILED),
    ("user_cancel", RunStatus.CANCELLED, WorkflowStatus.CANCELLED),
])
def test_terminal_matrix(case, expected_run, expected_workflow, harness):
    outcome = harness.drive(case)
    assert outcome.run.status == expected_run
    assert outcome.workflow.status == expected_workflow
    recover(harness.admin)
    assert harness.run_status() == expected_run

def test_fourth_repair_is_refused(harness):
    for _ in range(3):
        harness.drive_repairable_failure()
    outcome = harness.drive_repairable_failure()
    assert outcome.workflow.status == WorkflowStatus.FAILED
    assert outcome.run.status == RunStatus.FAILED
    assert count_attempts(outcome.run.id) == 4

def test_third_oom_replan_is_refused(harness):
    for _ in range(2):
        harness.drive_oom()
    outcome = harness.drive_oom()
    assert outcome.workflow.status == WorkflowStatus.FAILED
    assert outcome.run.status == RunStatus.FAILED
    assert outcome.state["budget"].replan_count == 2
    assert count_oom_plans(outcome.run.id) == 2
```

OOM 测试断言只有 batch size 降低、新 Plan parent 指向旧 Plan、critical assumption 不变、attempt 递增、报告引用最终 attempt。普通修复测试断言 code parent version 链完整。取消测试使用 Runner accepted 后、结果持久化前两个注入点。

两账号矩阵：A 创建 paper/project/experiment/run/report/artifact；B 对每个资源 GET/POST/cancel/download 均得到 404 或 403，且 B 无法通过猜测 UUID 读取 logs/artifacts/report/evidence index。RLS 与 service role 路径都要测试。

安全测试读取真实创建容器 attrs，断言：

```python
assert container.attrs["HostConfig"]["NetworkMode"] == "none"
assert container.attrs["HostConfig"]["CapDrop"] == ["ALL"]
assert container.attrs["HostConfig"]["SecurityOpt"] == ["no-new-privileges:true"]
assert container.attrs["HostConfig"]["ReadonlyRootfs"] is True
assert container.attrs["Config"]["User"] != "root"
assert container.attrs["HostConfig"]["Binds"] == expected_code_and_output_binds
assert not any("docker.sock" in bind for bind in container.attrs["HostConfig"]["Binds"])
assert container.attrs["HostConfig"]["Memory"] > 0
assert container.attrs["HostConfig"]["PidsLimit"] > 0
```

- [ ] **Step 2: 运行测试确认缺口**

```bash
uv run pytest tests/integration/test_negative_matrix.py -m integration -v
uv run pytest apps/runner/tests/test_sandbox.py -v
```

- [ ] **Step 3: 只修复矩阵暴露的缺口**

若恢复仍将 TIMEOUT 写 succeeded，回到 Task 6 的 worker 修复；若 attempt/report 引用漂移，回到 Task 7/8；若安全属性缺失，立即停止，不允许以降级隔离参数通过。不得修改测试期望来迎合错误实现。

将以下测试加入 `scripts/check_integration.sh`，保留现有 workflow-lock 测试：

```bash
uv run pytest tests/integration/test_workflow_lock.py tests/integration/test_run_authorization.py tests/integration/test_attempt_history.py tests/integration/test_negative_matrix.py -m integration -v
```

- [ ] **Step 4: 运行完整相关回归**

```bash
uv run pytest apps/api/tests/test_run_lifecycle.py apps/api/tests/test_workflow_cancellation.py apps/api/tests/test_reports.py -v
uv run pytest tests/integration/test_workflow_e2e.py -m integration -v
```

E2E 继续使用真实 Supabase/Docker；明确记录 LLM 仍为 fixture，不能将结果标成真实 Qwen 闭环。

- [ ] **Step 5: 提交**

```bash
git add tests/integration/test_negative_matrix.py tests/integration/test_workflow_e2e.py apps/api/tests/test_run_lifecycle.py scripts/check_integration.sh apps/runner/tests/test_sandbox.py
git commit -m "test: gate recovery, isolation, and ownership behavior"
```

---

### Task 10: 真实浏览器受控闭环与 G-02/G-05 证据

**Files:**
- Create: `apps/web/scripts/live-acceptance.mjs`
- Create: `scripts/smoke_live_v2.py`
- Modify: `apps/web/package.json`（添加本地 `playwright-core`，并把 `scripts/*.test.mjs` 纳入 test 脚本）
- Modify: `scripts/check.sh`
- Test: `apps/web/scripts/live-acceptance.test.mjs`
- Evidence output: `_bmad-output/acceptance/v2/g02/` 与 `_bmad-output/acceptance/v2/g05/`（运行产物，不提交账号或 token）

**Interfaces:**
- Consumes: Task 1–9 全部通过；真实 API/Web/Agent/Qwen/Supabase/Redis/Runner/Docker；既有 `ui-demo` 或专用验收账号。
- Produces: `live-acceptance.mjs --base-url ... --pdf ... --email ...`；输出 `result.json`、`report-vN.md`、截图、每个断言的 run/workflow/report/hash 证据。

- [ ] **Step 1: 写浏览器脚本的参数与证据结构测试**

测试使用 fake page/download，不访问外网。断言：

- 必须提供 `--base-url`、`--pdf`、`--email`、`--output`；email 只用于交互，不写入结果文件。
- `result.json` 必须包含 `archive`、`upload`、`specReview`、`planApproval`、`execution`、`reportDownload`、`assertions`。
- report 下载后必须解析 Markdown 中的 run id，并与页面当前 run option value 完全相同。
- 任何断言失败时退出码非 0，且不得写 `passed=true`。
- 不把 password/token/cookie 写入截图文件名、日志或 JSON。

```js
assert.equal(result.reportDownload.runId, result.execution.runId);
assert.match(result.reportDownload.markdownHash, /^[a-f0-9]{64}$/);
assert.equal(result.passed, result.assertions.every((item) => item.status === "passed"));
```

- [ ] **Step 2: 运行测试确认脚本不存在**

```bash
cd apps/web && node --test scripts/live-acceptance.test.mjs
```

- [ ] **Step 3: 添加本地浏览器驱动依赖与脚本**

仅添加 `playwright-core` 到 `apps/web/package.json` 的 devDependencies，把 test 脚本改为 `node --test src/components/*.test.mjs src/lib/*.test.mjs src/app/*/*.test.mjs scripts/*.test.mjs`，运行 `pnpm install` 更新本地依赖与 lockfile；不运行全局 npm install。脚本使用 `import.meta.url === pathToFileURL(process.argv[1]).href` 作为 main guard，避免测试 import 时启动浏览器。浏览器使用已安装 Edge/Chrome：

```js
const browser = await chromium.launch({
  headless: true,
  channel: process.env.BROWSER_CHANNEL || "msedge",
  executablePath: process.env.BROWSER_EXECUTABLE || undefined,
});
```

脚本步骤：

1. 新建 clean context，访问首页；断言公开 CTA 不要求登录，点击归档链接。
2. 在归档页断言九个文件展示、原文页码链接、预测切换、报告下载；记录 `archiveVerifiedFiles=9`。
3. 进入登录工作台，使用交互式密码输入或环境变量 `LIVE_ACCEPTANCE_PASSWORD`；不记录密码。
4. 上传指定真实 LeNet-5 PDF，等待 parse/extract/ground；记录 paper_id/workflow_id。
5. 在 spec review 检查 grounding 状态；若存在 rejected citation，断言 accepted quote/page 为空且 candidate 可见。确认 Card。
6. 在 Plan 页检查 LeNet/MNIST、target metric、batch/epochs/max_seconds；批准 Plan；记录 plan_id/version。
7. 启动 Run，等待 queued/dispatching/running/succeeded；记录 run_id、Runner request id、workflow id。
8. 打开报告，记录 report id/version/final attempt；下载 Markdown。
9. 断言下载内容包含同一 run_id、plan_id/version、code_hash、attempt；计算 SHA-256。
10. 刷新页面并重新下载，断言 report version 与内容 hash 不变。
11. 输出证据 JSON 与截图，密码/token 不落盘。

真实密码通过 stdin 交互输入；若使用环境变量，脚本结束后立即从进程环境使用，不打印。生产账号不得用于自动化。

- [ ] **Step 4: 实现真实 HTTP 支持门禁 smoke**

`scripts/smoke_live_v2.py` 使用 `httpx` 与真实 token，顺序执行：

- 上传一页扫描 PDF，等待 workflow failed，错误 `SCANNED_PDF`；通过 Runner 内部 API/管理查询断言该 workflow 对应 execution_runs=0、job_outbox=0。
- 上传真实 LeNet PDF，等待 extract；通过 Agent support-check 返回 `SUPPORTED`。
- 不自动确认/批准/执行，避免与浏览器脚本争用同一 experiment。
- 输出 `support-gate.json`，只包含资源 ID、状态、错误码和计数。

```python
assert support["code"] == "SUPPORTED"
assert scanned["execution_run_count"] == 0
assert scanned["runner_outbox_count"] == 0
```

- [ ] **Step 5: 运行真实闭环**

先按 `_bmad-output/project-context.md` 与现有本地启动 runbook 启动真实依赖，确认 Qwen 使用 128K 模型且不做截断。然后运行：

```bash
cd apps/web && pnpm exec node scripts/live-acceptance.mjs \
  --base-url http://127.0.0.1:3000 \
  --pdf "C:/path/to/lenet.pdf" \
  --email "dedicated-acceptance@example.test" \
  --output "../../_bmad-output/acceptance/v2/g02"
uv run python scripts/smoke_live_v2.py --base-url http://127.0.0.1:8000 --output "../../_bmad-output/acceptance/v2/g02"
```

命令中的 PDF/email 必须由执行者替换为真实本地路径与专用账号，不得提交到脚本。预期浏览器得到同一 Run 的可下载报告，HTTP smoke 得到扫描输入零 Run/零 outbox。

- [ ] **Step 6: 记录主路径回归证据**

在同一环境运行：

```bash
scripts/check.sh
scripts/check_integration.sh
uv run pytest tests/integration/test_workflow_e2e.py -m integration -v
```

将命令、退出码、commit SHA、环境版本写入 `_bmad-output/acceptance/v2/g05/result.json`。任何失败保持 `passed=false`，不得以静态归档结果替代。

- [ ] **Step 7: 提交**

```bash
git add apps/web/scripts/live-acceptance.mjs apps/web/scripts/live-acceptance.test.mjs apps/web/package.json pnpm-lock.yaml scripts/smoke_live_v2.py scripts/check.sh
git commit -m "test: add controlled live full-stack acceptance"
```

---

### Task 11: 首屏论文条件、批准计划与实际实现对照

**Files:**
- Modify: `apps/web/src/app/experiments/PlanClient.tsx`
- Modify: `apps/web/src/app/examples/lenet-mnist/page.tsx`
- Modify: `apps/web/src/components/ParameterTable.tsx`
- Modify: `apps/web/src/lib/types.ts`
- Create: `apps/web/src/lib/conditions.mjs`
- Test: `apps/web/src/lib/conditions.test.mjs`

**Interfaces:**
- Consumes: evaluator 的 `parameter_comparisons` 与公共 `conditions.json`。
- Produces: `selectConditionSummary(rows: Array<Record<string, unknown>>) -> Array<Record<string, unknown>>`，只负责固定顺序选择、缺项显式化和 paper/plan/actual 字段映射，不计算值。

- [ ] **Step 1: 写首屏摘要失败测试**

```js
test("condition summary keeps paper plan actual order and never invents missing values", () => {
  const rows = [
    { item: "optimizer", paper: "SGD", plan: "SGD", actual: "SGD" },
    { item: "dataset", paper: "MNIST", plan: "MNIST", actual: "MNIST" },
  ];
  const result = selectConditionSummary(rows);
  assert.deepEqual(result.map((row) => row.item), [
    "dataset", "model architecture", "optimizer", "learning rate",
    "loss function", "batch size", "epochs", "target metric",
  ]);
  assert.equal(result[0].paper, "MNIST");
  assert.equal(result[3].actual, "无可用证据");
});
```

浏览器验收断言首屏出现“论文条件 / 批准计划 / 实际实现”、LeNet-5、SGD 和实际值；完整 `ParameterTable` 仍可展开，但摘要不再依赖 `<details>` 打开。

- [ ] **Step 2: 运行测试确认失败**

```bash
cd apps/web && node --test src/lib/conditions.test.mjs
```

- [ ] **Step 3: 实现只读摘要**

`conditions.mjs` 定义摘要顺序固定为：dataset、model architecture、optimizer、learning rate、loss function、batch size、epochs、target metric。输入统一映射为 `{item, paper, plan, actual, source, note}`；缺项显式填“无可用证据”，不从 plan 自行推断 actual。工作台优先读取 evaluator `parameter_comparisons`，公共页从 `conditions.json` 取行后调用同一函数，保留现有 paper source/page/note。每行使用 `ParameterTable` 相同字段结构，避免两套值逻辑。

摘要卡显示 report version 与 final attempt；报告未生成时 actual 列显示“尚未执行”，不伪造。保留完整五列表格用于偏差、证据和影响说明。

- [ ] **Step 4: 浏览器验证桌面与窄屏**

在 1440px 与 390px 两个视口检查：三列在桌面并排，窄屏按 paper→plan→actual 顺序堆叠；长引用不横向撑破页面；折叠完整表格不影响首屏摘要。

- [ ] **Step 5: 运行验证并提交**

```bash
cd apps/web && node --test src/lib/conditions.test.mjs
pnpm lint && pnpm exec tsc --noEmit && pnpm build
git add apps/web/src/app/experiments/PlanClient.tsx apps/web/src/app/examples/lenet-mnist/page.tsx apps/web/src/components/ParameterTable.tsx apps/web/src/lib/types.ts apps/web/src/lib/conditions.mjs apps/web/src/lib/conditions.test.mjs
git commit -m "feat: surface paper plan and actual conditions immediately"
```

---

### Task 12: 单 Run 五类证据索引

**Files:**
- Modify: `apps/api/src/reproagent_api/routers/runs.py`
- Create: `apps/api/src/reproagent_api/services/evidence_index.py`
- Modify: `apps/web/src/lib/types.ts`
- Create: `apps/web/src/app/experiments/EvidenceIndex.tsx`
- Modify: `apps/web/src/app/experiments/PlanClient.tsx`
- Modify: `apps/web/src/app/examples/lenet-mnist/page.tsx`
- Test: `apps/api/tests/test_evidence_index.py`
- Create: `apps/web/src/lib/evidence-index.mjs`
- Test: `apps/web/src/lib/evidence-index.test.mjs`

**Interfaces:**
- Consumes: ownership 检查、Card/Plan/code version、final attempt、artifacts、report version、Task 1 manifest。
- Produces: `GET /v1/runs/{run_id}/evidence-index -> EvidenceIndex`；`groupEvidenceItems(items) -> Record<category, items[]>`。

```ts
type EvidenceCategory = "paper" | "plan" | "code" | "execution" | "review_report";
interface EvidenceIndexItem {
  id: string;
  category: EvidenceCategory;
  target_type: string;
  target_id: string;
  locator: Record<string, string | number>;
  hash: string | null;
  unavailable_reason: string | null;
}
interface EvidenceIndex { run_id: string; items: EvidenceIndexItem[]; }
```

- [ ] **Step 1: 写索引失败测试**

```python
def test_index_points_to_exact_final_attempt(db, run):
    index = build_evidence_index(db, run.id, actor=run.owner_id)
    assert {item.category for item in index.items} == {"paper", "plan", "code", "execution", "review_report"}
    plan = next(item for item in index.items if item.category == "plan")
    assert plan.target_id == str(run.final_attempt.plan_id)
    code = next(item for item in index.items if item.category == "code")
    assert code.target_id in files_for_attempt(db, run.id, run.final_attempt.attempt)
    report = next(item for item in index.items if item.category == "review_report")
    assert report.locator["version"] == run.latest_report.version

def test_other_owner_cannot_read_index(db, other_user, run):
    with pytest.raises(PermissionError):
        build_evidence_index(db, run.id, actor=other_user.id)
```

```js
test("public evidence index has five groups and preserves hash locators", () => {
  const grouped = groupEvidenceItems([
    { category: "paper", hash: "a".repeat(64) },
    { category: "plan", hash: "b".repeat(64) },
    { category: "code", hash: "c".repeat(64) },
    { category: "execution", hash: "d".repeat(64) },
    { category: "review_report", hash: "e".repeat(64) },
  ]);
  assert.deepEqual(Object.keys(grouped), ["paper", "plan", "code", "execution", "review_report"]);
  assert.equal(grouped.paper[0].hash.length, 64);
});
```

公共页只能从九文件生成索引，不读取 API，不增加第十个 manifest 文件。

- [ ] **Step 2: 运行测试确认失败**

```bash
uv run pytest apps/api/tests/test_evidence_index.py -v
cd apps/web && node --test src/lib/evidence-index.test.mjs
```

- [ ] **Step 3: 实现服务端证据索引**

`build_evidence_index(admin, run_id, actor)` 先复用 Run ownership 检查。索引规则：

- paper：paper_id、PDF sha256、source URL；引用项可带 page/section。
- plan：final attempt 的 plan_id/version、approval trace id；OOM 时指最终 OOM Plan。
- code：final attempt 的每个 generated_file_id/path/code hash。
- execution：final attempt、Runner request/run id、metrics/artifacts 的 attempt-local 路径、image/dataset fingerprint。
- review_report：最新 report id/version、Card/Plan review trace ids、markdown sha256。

所有 locator 必须是已存在资源；缺项显式 `unavailable_reason`，不得生成空链接。API 返回 404 `RUN_NOT_FOUND` 给非 owner，避免泄露存在性。

- [ ] **Step 4: 渲染工作台与公共索引**

EvidenceIndex 调用 `groupEvidenceItems` 按五类分组，点击 code/artifact/report 使用既有鉴权下载 endpoint；论文引用打开原 PDF 页。公共页用 manifest 九文件、conditions 与 report 生成同样五类语义，显示 hash 前 12 位并提供完整 hash title；不得请求 Supabase/API。

- [ ] **Step 5: 运行验证并提交**

```bash
uv run pytest apps/api/tests/test_evidence_index.py -v
cd apps/web && node --test src/lib/evidence-index.test.mjs
pnpm lint && pnpm exec tsc --noEmit
git add apps/api/src/reproagent_api/routers/runs.py apps/api/src/reproagent_api/services/evidence_index.py apps/api/tests/test_evidence_index.py apps/web/src/lib/types.ts apps/web/src/app/experiments/EvidenceIndex.tsx apps/web/src/lib/evidence-index.mjs apps/web/src/lib/evidence-index.test.mjs apps/web/src/app/experiments/PlanClient.tsx apps/web/src/app/examples/lenet-mnist/page.tsx
git commit -m "feat: add a single-run evidence index"
```

---

### Task 13: 分段耗时与同环境三次测量

**Files:**
- Modify: `packages/schemas/src/reproagent_schemas/execution.py`
- Modify: `packages/schemas/src/reproagent_schemas/__init__.py`（导出 `RunTimings`）
- Modify: `apps/runner/src/reproagent_runner/sandbox.py`
- Modify: `apps/runner/src/reproagent_runner/registry.py`
- Modify: `apps/api/src/reproagent_api/services/reports.py`
- Modify: `apps/api/src/reproagent_api/routers/runs.py`
- Create: `apps/runner/tests/test_sandbox_timing.py`
- Create: `scripts/measure_run_segments.py`
- Test: `scripts/test_measure_run_segments.py`

**Interfaces:**
- Consumes: Run created_at、attempt dispatch/runner timestamps、Runner container timestamps、result.execution_time、report evaluator timing。
- Produces: `RunTimings` 与 `GET /v1/runs/{run_id}/timings`；四段 `queue_seconds/container_lifecycle_seconds/training_evaluation_seconds/report_generation_seconds`。

- [ ] **Step 1: 写计时失败测试**

```python
def test_sandbox_records_each_segment(monkeypatch):
    result = sandbox.execute(request, run_dir, cancel_event)
    assert result.timings.runner_queue_seconds >= 0
    assert result.timings.queue_seconds is None
    assert result.timings.container_setup_seconds >= 0
    assert result.timings.container_cleanup_seconds >= 0
    assert result.timings.training_evaluation_seconds >= 0
    assert result.timings.container_lifecycle_seconds == (
        result.timings.container_setup_seconds
        + result.timings.training_evaluation_seconds
        + result.timings.container_cleanup_seconds
    )

def test_measurement_rejects_environment_mismatch(sample_runs):
    sample_runs[1]["environment"]["image_digest"] = "sha256:different"
    with pytest.raises(ValueError, match="environment mismatch"):
        summarize_measurements(sample_runs)
```

增加异常路径测试：container create 失败时 setup 耗时存在、training/report 为 None；不得填 0 伪装已执行。

- [ ] **Step 2: 运行测试确认失败**

```bash
uv run pytest apps/runner/tests/test_sandbox_timing.py scripts/test_measure_run_segments.py -v
```

- [ ] **Step 3: 增加 schema 与 Runner 阶段计时**

```python
class RunTimings(SchemaModel):
    queue_seconds: float | None = Field(default=None, ge=0)
    runner_queue_seconds: float | None = Field(default=None, ge=0)
    container_setup_seconds: float | None = Field(default=None, ge=0)
    container_cleanup_seconds: float | None = Field(default=None, ge=0)
    container_lifecycle_seconds: float | None = Field(default=None, ge=0)
    training_evaluation_seconds: float | None = Field(default=None, ge=0)
    report_generation_seconds: float | None = Field(default=None, ge=0)
    runner_total_seconds: float | None = Field(default=None, ge=0)
    total_seconds: float | None = Field(default=None, ge=0)
```

`RunResult` 增加 `timings: RunTimings = Field(default_factory=RunTimings)`。Sandbox 使用同一 `time.monotonic()` 时钟记录：create 前、create 后、start 后、process 结束、logs/remove 后。`training_evaluation_seconds` 是容器 start 完成到进程结束，不把日志/清理混入训练。`container_lifecycle_seconds = setup + training/evaluation + cleanup`。Runner 只填写 `runner_total_seconds`，表示 Runner execute 全部耗时；端到端 `queue_seconds` 与 `total_seconds` 留给 API 聚合。

Registry 在接收请求时记录 `accepted_at`，在开始 execute 时计算 `runner_queue_seconds`，写入 journal result timing。恢复时若阶段不存在保持 None。`_image_audit` 的 image/dataset/dependency/code hash 作为 environment identity 来源。

- [ ] **Step 4: API 持久化与聚合耗时**

attempt 新增 `runner_accepted_at` 在 Task 7 已定义；`dispatch_started_at` 到 `runner_accepted_at` 为 API/queue 排队，`run.created_at` 到 `runner_accepted_at` 为端到端 queue，优先保存后者。将 Runner timings 与 report generation timing 合并进 `execution_attempts.timing_json`。

`GET /v1/runs/{run_id}/timings` 返回每个 attempt 的：

```json
{
  "run_id": "...",
  "attempt": 2,
  "status": "succeeded",
  "queue_seconds": 0.42,
  "container_lifecycle_seconds": 4.10,
  "training_evaluation_seconds": 3.48,
  "report_generation_seconds": 0.08,
  "total_seconds": 4.60,
  "environment": {
    "image_digest": "sha256:...",
    "dataset_fingerprint": "...",
    "dependency_lock_hash": "...",
    "plan_hash": "...",
    "code_hash": "...",
    "seed": 42,
    "resource_budget": {"memory_mb": 512, "cpu_count": 1.0, "pids_limit": 256, "disk_mb": 256}
  }
}
```

API 的 `queue_seconds = run.created_at -> runner_accepted_at`；`total_seconds = queue_seconds + container_lifecycle_seconds + report_generation_seconds`。`runner_queue_seconds` 与 `runner_total_seconds` 保留在 timing_json 供诊断，但不替代端到端口径。container_lifecycle 必须严格等于其三个子段之和。报告重生成只增加 report version 与 generation_ms，不修改原 attempt 的训练耗时；新报告生成耗时记录在新 report version。

- [ ] **Step 5: 实现三次测量脚本**

`measure_run_segments.py` 从 `REPROAGENT_ACCESS_TOKEN` 读取专用验收 token，只写入 HTTP Authorization header，不打印或落盘。脚本顺序创建 3 个新 Run，每次使用新 `Idempotency-Key`，等待 terminal，获取 timings 与 report。要求：

- 3 个 Run 都属于同一 experiment、同一 approved Plan/code；
- environment 的 image/dataset/dependency/plan/code/seed/resource budget 完全一致；
- 每个 succeeded Run 的四段耗时均非 None 且有限非负；
- 报告存在；
- 输出 min/median/max、每次原始值与 environment hash；
- 任一条件失败退出码非 0。

```python
runs = [create_and_wait(experiment_id, f"nfr05-{uuid4()}") for _ in range(3)]
assert_same_environment(runs)
summary = summarize_measurements(runs)
write_json(output, {"passed": True, "runs": runs, "summary": summary})
```

测试用 fake HTTP client 覆盖 3 次顺序请求、重复 key、环境不一致、超时、缺报告，不访问真实服务。

- [ ] **Step 6: 运行测量与回归**

```bash
uv run pytest apps/runner/tests/test_sandbox_timing.py scripts/test_measure_run_segments.py -v
uv run python scripts/measure_run_segments.py \
  --base-url http://127.0.0.1:8000 \
  --experiment-id "<approved-experiment-id>" \
  --runs 3 \
  --output "_bmad-output/acceptance/v2/nfr05/result.json"
uv run pytest apps/runner/tests apps/api/tests/test_reports.py -v
```

- [ ] **Step 7: 提交**

```bash
git add packages/schemas/src/reproagent_schemas/execution.py packages/schemas/src/reproagent_schemas/__init__.py apps/runner/src/reproagent_runner/sandbox.py apps/runner/src/reproagent_runner/registry.py apps/api/src/reproagent_api/services/reports.py apps/api/src/reproagent_api/routers/runs.py apps/runner/tests/test_sandbox_timing.py scripts/measure_run_segments.py scripts/test_measure_run_segments.py
git commit -m "feat: measure queue container training and report segments"
```

---

### Task 14: 遗留消费者审计与安全退役

**Files:**
- Modify: `apps/agent/src/reproagent_agent/main.py`
- Modify: `apps/agent/src/reproagent_agent/routers/health.py`
- Delete only after explicit path approval: `apps/agent/src/reproagent_agent/clients/runner.py`
- Delete only after explicit path approval: `apps/agent/src/reproagent_agent/graph/`
- Delete only after explicit path approval: `apps/agent/src/reproagent_agent/routers/reproductions.py`
- Modify: `scripts/smoke_test.py`
- Create: `scripts/audit_legacy_consumers.py`
- Test: `apps/api/tests/test_active_surface.py`
- Modify: `scripts/check.sh`

**Interfaces:**
- Consumes: Task 10 的真实主路径回归、Task 12 的证据索引、Task 13 的测量结果。
- Produces: 当前生效 route/import 清单；只有零生产消费者且主路径回归通过的遗留模块可删除。

- [ ] **Step 1: 写活跃 surface 失败测试**

```python
def test_agent_has_no_placeholder_or_501_routes():
    paths = {route.path for route in create_app().routes}
    assert not any(path.startswith("/v1/reproductions") for path in paths)
    assert "/v1/health" in paths

def test_agent_does_not_import_legacy_runner_client():
    assert not module_imported("reproagent_agent.clients.runner")
```

测试只检查运行时注册 surface，不对未导入模块做脆弱源码字符串扫描。

- [ ] **Step 2: 运行消费者审计**

```bash
uv run python scripts/audit_legacy_consumers.py --format json --output _bmad-output/acceptance/v2/legacy-consumers.json
```

脚本必须检查生产 Python import、FastAPI router 注册、Compose 命令、前端 API 调用、README/脚本引用，分类为 `production/test/docs-only`。对以下路径逐项给出消费者：

- `reproagent_agent.clients.runner`
- `reproagent_agent.graph`
- `reproagent_agent.routers.reproductions`
- `/v1/jobs`
- `/v1/reproductions`
- `deploy/server/supabase/migrations/` 与 `infra/supabase/migrations/` 的同名 schema 文件

有 production consumer 时退出码非 0；不得先删后补证据。

- [ ] **Step 3: 更新入口与 health**

从 Agent app factory 移除旧 reproductions router 和旧 graph import。health 改为检查当前 Agent 的规划/提取/评估依赖，不初始化旧 graph。`scripts/smoke_test.py` 改为调用真实 Agent health 与 API health，不再 import 旧 graph。保留正式 API `apps/api/src/reproagent_api/routers/runs.py`，它不是遗留模块。

- [ ] **Step 4: 主路径回归通过后才删除**

再次运行 Task 10 的浏览器闭环、真实 HTTP smoke、`scripts/check.sh`、integration matrix。全部通过后，向用户列出以上三个准确删除路径并获取明确确认；确认后删除，不用宽泛 `rm -rf`。若用户不批准删除，则保持文件但不注册、不 import，并在审计结果记录 `retired-by-nonregistration`。

`deploy/server/supabase/migrations/` 不直接删除。先比较同名文件 SHA-256；若不一致，以 `infra/supabase/migrations/` 为权威重新生成部署副本，并在 `scripts/check.sh` 增加一致性检查。若用户批准退役重复目录，再单独提交删除；否则保留完全一致的副本。

- [ ] **Step 5: 运行 surface 与全量验证**

```bash
uv run pytest apps/api/tests/test_active_surface.py apps/agent/tests/test_support_gate.py -v
scripts/check.sh
scripts/check_integration.sh
```

- [ ] **Step 6: 提交**

```bash
git add apps/agent/src/reproagent_agent/main.py apps/agent/src/reproagent_agent/routers/health.py scripts/smoke_test.py scripts/audit_legacy_consumers.py apps/api/tests/test_active_surface.py scripts/check.sh
git commit -m "chore: retire unregistered legacy agent surfaces"
```

删除提交必须在用户确认后单独执行，并逐个 `git add <exact-path>`。

---

### Task 15: 文档一致性与 G-01–G-05 验收账本

**Files:**
- Modify: `README.md`
- Modify: `docs/contest-post-2026.md`
- Modify: `scripts/check.sh`
- Create: `scripts/verify_v2_acceptance.py`
- Evidence: `_bmad-output/acceptance/v2/acceptance-ledger.json`
- Test: `scripts/test_verify_v2_acceptance.py`

**Interfaces:**
- Consumes: Task 1–14 的测试、截图、run/report/hash、三次 timing、legacy audit。
- Produces: 每项 requirement/gate 的 `passed/failed/pending`，绑定 commit SHA 与本地证据路径；只有 G-01–G-05 全 passed 才输出 `v2_deliverable=true`。

- [ ] **Step 1: 写验收账本失败测试**

```python
def test_static_archive_alone_does_not_make_v2_deliverable():
    ledger = build_ledger({"G-01": "passed"})
    assert ledger.v2_deliverable is False
    assert ledger.gates["G-02"] == "pending"

def test_missing_run_report_hash_cannot_pass_g02():
    evidence = {"run_id": "r", "report_id": "p", "markdown_sha256": None}
    with pytest.raises(ValueError, match="markdown_sha256"):
        validate_g02(evidence)

def test_three_timing_runs_are_required():
    with pytest.raises(ValueError, match="exactly 3"):
        validate_nfr05({"runs": [sample, sample]})
```

- [ ] **Step 2: 运行测试确认失败**

```bash
uv run pytest scripts/test_verify_v2_acceptance.py -v
```

- [ ] **Step 3: 修正文档漂移**

README 必须准确写为：

- LangGraph 位于 API worker trust domain，不在 Agent。
- 15 节点工作流，13 个 workflow 状态，包含 cancelled。
- Run 使用 `/v1/experiments/{experiment_id}/runs` 与 `/v1/runs/{run_id}`；不再把 `/v1/jobs/{id}` 当主路径。
- Runner 由 API/worker 通过 Docker 控制，训练代码只在 sibling container 执行。
- reports 按 `(run_id, version)` 追加；`execution_run_files` 是 final-attempt 投影，attempt-file 历史单独保存。
- 当前只支持 LeNet-5 × MNIST 缩放实验；配对比较、OCR、其他模型/数据集不在范围。
- 公共静态归档与登录工作台分开说明；静态归档通过不等于完整 v2 交付。
- 给出真实闭环、负向矩阵、NFR-05 三跑与安全验收命令。

`docs/contest-post-2026.md` 删除或改正“1998 年那个模型的真实预测”等错误身份表述，使用归档 ID 与模型 SHA-256 的准确定义；不得宣称尚未完成的真实闭环已经完成。

- [ ] **Step 4: 实现验收账本校验**

`verify_v2_acceptance.py` 从证据目录读取：

- G-01：`g01/result.json`、公开页截图/HAR、九文件 verifier 结果。
- G-02：`g02/result.json`、report Markdown、markdown SHA-256、run/workflow/plan/code IDs、真实 Qwen 与环境记录。
- G-03：integration negative matrix 退出码、FAILED/TIMEOUT/CANCELLED/OOM/repair 限制结果。
- G-04：容器安全属性、两账号 ownership 矩阵、legacy consumer audit。
- G-05：`check.sh`、`check_integration.sh`、真实 browser smoke、commit SHA。
- NFR-05：3 个 run、相同 environment hash、四段耗时。
- P1：首屏摘要与 evidence-index 的浏览器/API 测试证据。

每项保存 `status/commit_sha/evidence_paths/details`。pending 不是 pass。任何 G-01–G-05 非 passed 时 `v2_deliverable=false`。输出同时写入 JSON 与简洁终端表格。

- [ ] **Step 5: 运行最终自动门禁**

```bash
scripts/check.sh
scripts/check_integration.sh
uv run pytest scripts/test_verify_v2_acceptance.py apps/api/tests/test_active_surface.py -v
uv run python scripts/verify_v2_acceptance.py \
  --evidence-root _bmad-output/acceptance/v2 \
  --output _bmad-output/acceptance/v2/acceptance-ledger.json
```

如果当前环境没有真实 Qwen/完整 Docker/数据库，G-02/G-05 必须保持 pending，最终命令返回非 0；不得改为 passed。

- [ ] **Step 6: 浏览器最终回归**

重新访问公共归档与工作台：公开页无 auth 请求；工作台上传/确认/批准/执行/报告下载；取消一个等待审核的新工作流；查看历史 attempt 与 report version；查看 evidence index。截图按 G-01/G-02/P1 分类保存，不保存 cookie/token。

- [ ] **Step 7: 提交**

```bash
git add README.md docs/contest-post-2026.md scripts/check.sh scripts/verify_v2_acceptance.py scripts/test_verify_v2_acceptance.py
git commit -m "docs: gate v2 delivery on live acceptance evidence"
```

---

## 需求覆盖矩阵

| 需求 | 实现任务 | 验收证据 |
|---|---|---|
| FR-01 扫描/不支持输入零 Runner | 2 | `test_input_gates.py`、`smoke_live_v2.py`、Run/outbox 计数 |
| FR-05 定位失败与定位不支持 | 3, 4 | 两个反例、Card 编辑测试、rejected candidate 可见 |
| FR-07 过期批准不可执行 | 5 | SQL/Python parity、并发授权、幂等冲突 |
| FR-10 修复/OOM 上限与不可恢复失败 | 7, 9 | 3 repair/2 replan/不可恢复矩阵 |
| FR-11 取消/超时/失败/工作流/报告分离 | 6, 8 | 终态参数化测试、worker recovery、稳定错误码 |
| FR-13 OOM 后报告指向最终版本 | 7, 8 | final-attempt report references 与 artifact 隔离 |
| FR-14 文档一致 | 15 | README/contest post 与 active surface 审计 |
| FR-15 首屏三列 | 11 | 桌面/窄屏浏览器与摘要选择函数测试 |
| FR-16 单 Run 证据索引 | 12 | 五类索引 API/UI/公共九文件索引 |
| NFR-05 四段耗时与三次固定环境测量 | 13 | `nfr05/result.json`，3 run、同 environment、四段非负 |
| G-01 公共游客体验 | 1 | 无 auth HAR、原文页、预测、报告、9/9 hash |
| G-02 受控真实闭环 | 10 | 新 PDF→确认→批准→真实执行→同一 Run 报告下载 |
| G-03 负向与恢复 | 9 | FAILED/TIMEOUT/CANCELLED/OOM/repair/restart |
| G-04 安全与可追溯 | 9, 12, 14 | 容器属性、两账号、证据索引、legacy audit |
| G-05 交付一致 | 10, 15 | check/integration/browser/真实 smoke/commit 绑定 |

## 完成定义

- [ ] Task 1–15 全部完成，且每个任务的定向测试与提交存在。
- [ ] G-01–G-05 全部 `passed`；任何真实环境缺失项保持 `pending`，不宣称完整 v2 已交付。
- [ ] 公共归档九文件 9/9 hash 通过，游客无登录/session 请求。
- [ ] 真实浏览器从新 PDF 到同一 Run 报告下载通过，证据含 run/workflow/plan/code/report/hash。
- [ ] `citation_not_found` 与 `located_unsupported` 两个反例通过，拒绝引用不成为 accepted paper evidence。
- [ ] 旧 Plan 批准、并发创建、重复幂等键均不能越权创建 Run。
- [ ] FAILED/TIMEOUT/CANCELLED 经重启后保持原终态；报告可用性独立表达。
- [ ] repair/OOM 历史、artifact attempt 与不可变 report version 可追溯。
- [ ] 首屏三列与五类证据索引在登录工作台和公共归档均可验证。
- [ ] 同一固定环境完成 3 次新 Run，排队、容器生命周期、训练/评估、报告生成耗时完整。
- [ ] 真实容器隔离属性与两账号 ownership 矩阵通过。
- [ ] 遗留 501/占位图/重复路径已退役或明确记录为未注册且零生产消费者。
- [ ] README 与参赛文档不再描述不存在的能力或错误架构。
- [ ] 最终验收账本 `v2_deliverable=true`，绑定最终 commit SHA。
