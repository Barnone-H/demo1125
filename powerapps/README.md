# Clinical Portfolio（Power Apps 可导入脚本：小白一步一步版）

你现在拿到的是：

- 一个**完整的数据模型**（放在 Dataverse）
- 一个**自动创建并导出 Solution zip 的脚本**
- 一个**新手向一键启动脚本**

> 目标：最后得到 `powerapps/dist/ClinicalPortfolio_unmanaged.zip`，然后在 Power Apps 里导入。

---

## 1. 这套方案解决什么问题？

系统以 `Patient Encounter` 为核心，满足你提出的完整教学闭环：

`Observe → Assess → Reflect → Feedback → Reason → Score`

并支持 4 周内重复记录，做纵向趋势分析。

特别是你提到的关键规则：

- **CREATE（临床推理）必须在同一 Encounter 的 Mini-CEX 与 DOPS 都完成后才可提交**。

这个规则已经在表结构和建议 Power Fx 里体现。

---

## 2. 目录说明

- `config/clinical-portfolio-schema.json`：数据结构定义（表、字段、选项值、关系）。
- `deploy/build-clinical-portfolio-solution.ps1`：主脚本（创建 Publisher、Solution、表、字段、关系，最后导出 zip）。
- `deploy/quick-start.ps1`：新手一键脚本（会提示你输入环境地址并自动执行主脚本）。

---

## 3. 如果你是 Mac 用户（你现在就按这个做）

> 以下命令适用于 macOS（zsh/bash 均可）。

### 3.1 安装 Homebrew（如果你还没有）

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

### 3.2 安装 PowerShell 7

```bash
brew install --cask powershell
pwsh --version
```

### 3.3 安装 .NET SDK（PAC CLI 需要）

```bash
brew install --cask dotnet-sdk
dotnet --version
```

### 3.4 安装 Power Platform CLI（pac）

```bash
dotnet tool install --global Microsoft.PowerApps.CLI.Tool
```

如果你之前装过，更新命令：

```bash
dotnet tool update --global Microsoft.PowerApps.CLI.Tool
```

把 dotnet global tools 加入 PATH（zsh）：

```bash
echo 'export PATH="$PATH:$HOME/.dotnet/tools"' >> ~/.zshrc
source ~/.zshrc
pac --version
```

---

## 4. 在 Mac 上一键执行（最推荐）

### 4.1 最稳妥（从 `powerapps` 目录执行）

```bash
cd /workspace/demo1125/powerapps
pwsh ./quick-start.ps1
```

### 4.2 也可以从 `deploy` 目录执行

```bash
cd /workspace/demo1125/powerapps/deploy
pwsh ./quick-start.ps1
```

然后脚本会问你环境地址，输入类似：

`https://yourorg.crm.dynamics.com`

它会自动做：

1. 登录（`pac auth create`）
2. 建 Publisher / Solution / 表 / 字段 / 关系
3. 导出 zip 到 `powerapps/dist/ClinicalPortfolio_unmanaged.zip`

---

## 5. Mac 上手动执行（可选）

```bash
cd /workspace/demo1125/powerapps
pwsh ./build-clinical-portfolio-solution.ps1 \
  -EnvironmentUrl "https://YOUR_ENV.crm.dynamics.com" \
  -SchemaPath "./config/clinical-portfolio-schema.json" \
  -OutputZip "./dist/ClinicalPortfolio_unmanaged.zip"
```

---

## 6. 导入到 Power Apps（浏览器里操作）

1. 打开 https://make.powerapps.com
2. 右上角切到你的目标环境。
3. 左侧进入 **Solutions**。
4. 点击 **Import solution**。
5. 选择文件：
   `powerapps/dist/ClinicalPortfolio_unmanaged.zip`
6. 等待导入完成。

---

## 7. 导入后你应该看到的核心表

- Placement
- Patient Encounter
- Observation Assessment（Mini-CEX / DOPS）
- Self Assessment
- Supervisor Feedback
- Clinical Reasoning
- Reasoning Rubric Score

---

## 8. CREATE 资格规则（关键）

### 8.1 业务解释

同一 Encounter 必须同时存在：

- 1 条 Mini-CEX
- 1 条 DOPS

才允许进入 `Awaiting CREATE Submission`。

### 8.2 建议 Power Fx

```powerfx
With(
    {
        hasMini: CountRows(Filter(crd_observationassessments, crd_encounter = varEncounter && crd_assessmenttype = 'Mini-CEX')) > 0,
        hasDops: CountRows(Filter(crd_observationassessments, crd_encounter = varEncounter && crd_assessmenttype = 'DOPS')) > 0
    },
    hasMini && hasDops
)
```

```powerfx
If(
    varHasMini && varHasDops,
    Patch(
        crd_encounters,
        varEncounter,
        {
            crd_cyclestatus: 'Awaiting CREATE Submission',
            crd_iscreateeligible: true
        }
    )
)
```

---

## 9. Mac 常见报错与处理



### 报错 0：`The argument './quick-start.ps1' is not recognized`

这说明你当前目录里没有这个脚本。先执行：

```bash
pwd
ls
```

如果你没有看到 `quick-start.ps1`，请切到项目的 `powerapps` 目录：

```bash
cd /workspace/demo1125/powerapps
ls
pwsh ./quick-start.ps1
```

### 报错 1：`pac: command not found`

- 原因：`~/.dotnet/tools` 不在 PATH。
- 处理：把 PATH 写入 `~/.zshrc` 并 `source ~/.zshrc`（见上面 3.4）。

### 报错 2：登录后脚本仍提示 token 获取失败

- 处理顺序：
  1. `pac auth list` 看是否有 active profile
  2. 没有就重跑：`pac auth create --url https://yourorg.crm.dynamics.com`
  3. 再跑脚本

### 报错 3：权限不足（403）

- 原因：账号无 Dataverse 自定义权限。
- 处理：让管理员给你 System Customizer（或等效）权限。

---

## 10. 下一步（我可以继续给你）

如果你希望“真正可直接用”，下一步我可以继续生成：

1. 学生端 Canvas App（Encounter + Self + CREATE）
2. 导师端审核 App（评分 + 反馈 + Rubric）
3. 趋势 Dashboard（时间线、分数曲线、改进趋势）

