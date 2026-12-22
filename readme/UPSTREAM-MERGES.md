# 上游合并维护记录

[持续演进路线图](ROADMAP.md) · 每次合并后在这里追加记录，并同步更新路线图的当前进度。

## 2026-12-22 · v1.20.5

**结论：保留现有解锁徽章架构，暂不做专项解耦。** 继续沿用上游的组件、配置模型和内核接口，在原有流程中保留必要的直接调用。未来一到两次合并中，若同一处反复出现同类冲突，或实际发生功能回归，再评估局部调整。

### 本次基线

合并提交 `309f7eb8` 对应上游发布分支 `1424c808`。上游变更涉及 347 个文件，5 个文件冲突。主要原因是上游拆分 Dart 文件和双方修改配置模型。节点卡片自动合并成功，但徽章设置页的保存对话框导入路径仍需手动修正。自动合并后也要检查接口调用和导入。

独立的 `unlock.db` 是这次合并后新增的，尚未经历下一次上游合并。Go 层用 bbolt 按订阅、节点和平台保存最新结果，与 `delay.db` 分离。Flutter 负责检测、内存缓存和批量提交。旧 SharedPreferences 记录不导入。

### 下次合并复查

| 位置 | 重点检查 |
| --- | --- |
| `lib/state/media_unlock.dart`、`lib/pages/media_unlock/batch_sheet.dart` | 单项和批量检测、超时和失败是否仍能更新徽章。切换节点或订阅后，迟到的结果是否写错位置。 |
| `lib/views/proxies/card.dart`、`unlock_tags.dart` | 三种卡片布局中徽章是否挤占延迟显示。嵌套代理组切换后徽章是否跟随实际节点。 |
| `lib/common/media_unlock_store.dart`、`lib/controller.dart`、`lib/controller/`、`lib/state/global_tasks.dart` | 启动、切换和删除订阅、进入后台及退出时的加载与写入顺序。关注队列、重试和删除逻辑是否反复需要改动。 |
| `core/unlock_store.go`、`core/action.go`、`core/constant.go`、`core/hub.go`、`lib/clash/core.dart` | 核对接口名称、参数、返回值和数据库生命周期。确认重启后记录可恢复，清空延迟历史不影响徽章。 |

建议在仓库根目录运行以下检查，配置模型有变化时先重新生成相关代码。

```sh
dart analyze lib test
flutter test test/common/media_unlock_store_test.dart test/views/proxies/card_footer_test.dart
(cd core && go test -mod=readonly . -run 'UnlockStore|Delay')
```

下次在本文件追加版本、合并提交、实际冲突与原因、自动合并后发现的回归、验证结果和是否需要局部重构的判断。区分生成文件冲突与需要手工迁移的业务逻辑。

## 版本复盘模板

复制以下内容作为新版本记录，保留之前的判断以便对照。

```markdown
## YYYY-MM-DD · 上游版本

- 上游提交、合并提交与 PR 链接
- 上游触及的定制区域
- 生成文件冲突与业务逻辑冲突，分别记录原因和处理方式
- 自动合并后的回归及发现方式
- 测试结果、实机验证范围与尚未验证的场景
- 与前次重复的问题及本次维护成本
- 保持现状或局部调整的理由
- 下次优先复查项
```
