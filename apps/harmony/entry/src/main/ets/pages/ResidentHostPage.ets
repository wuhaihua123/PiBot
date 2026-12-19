import { ConfigurationConstant } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { PiBotStore } from '../core/PiBotStore';
import { HostProviderView, ResidentAgentView, ResidentHostInfoView } from '../core/model/ViewModels';
import { PiBotColors, resolveColors } from '../core/ThemeTokens';
import { PiBotIcon } from '../components/PiBotIcon';
import { getLanguage } from '../core/I18n';

/**
 * Resident Host management page (aligned with v0.2.2 ResidentHostScreen / HostBrowserSection / HostAgentsScreen).
 * Shows headless host status, Bot browser state, and configured external agents.
 */
@Entry
@Component
struct ResidentHostPage {
  @StorageProp('colorMode') colorMode: ConfigurationConstant.ColorMode =
    ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
  @StorageProp('statusBarHeightVp') statusBarHeightVp: number = 38;
  @State uiLang: 'zh' | 'en' = getLanguage();
  @State info: ResidentHostInfoView = {
    hostKind: 'desktop',
    setupNeeded: false,
    isolationAvailable: false,
    browserState: 'unknown',
    browserVersion: '',
    browserReason: '',
  };
  @State agents: Array<ResidentAgentView> = [];
  @State providers: Array<HostProviderView> = [];
  @State selectedProviderId: string = '';
  @State apiKeyInput: string = '';
  @State setupBusy: boolean = false;
  @State setupMessage: string = '';
  @State loading: boolean = true;

  private unsubscribe: (() => void) | null = null;

  aboutToAppear(): void {
    const store = PiBotStore.get();
    this.info = store.residentHostInfo;
    this.uiLang = getLanguage();
    this.unsubscribe = store.subscribe(() => {
      this.info = store.residentHostInfo;
      this.uiLang = getLanguage();
    });
    this.reloadAgents();
  }

  aboutToDisappear(): void {
    if (this.unsubscribe) {
      this.unsubscribe();
      this.unsubscribe = null;
    }
  }

  private async reloadAgents(): Promise<void> {
    this.loading = true;
    const store = PiBotStore.get();
    this.agents = await store.loadResidentAgents();
    this.providers = await store.loadHostProviders();
    if (!this.selectedProviderId && this.providers.length > 0) {
      this.selectedProviderId = this.providers[0].id;
    }
    this.loading = false;
  }

  private async saveSelectedProviderKey(): Promise<void> {
    if (!this.selectedProviderId || !this.apiKeyInput.trim() || this.setupBusy) return;
    this.setupBusy = true;
    this.setupMessage = '';
    const ok = await PiBotStore.get().saveHostProviderApiKey(this.selectedProviderId, this.apiKeyInput);
    this.setupBusy = false;
    if (ok) {
      this.apiKeyInput = '';
      this.setupMessage = this.uiLang === 'zh' ? '已保存并刷新主机模型列表' : 'Saved and refreshed host models';
      await this.reloadAgents();
    } else {
      this.setupMessage = this.uiLang === 'zh' ? '保存失败，请检查密钥格式或主机连接' : 'Save failed';
    }
  }

  private async testSelectedProvider(): Promise<void> {
    if (!this.selectedProviderId || this.setupBusy) return;
    this.setupBusy = true;
    this.setupMessage = '';
    const ok = await PiBotStore.get().testHostProvider(this.selectedProviderId);
    this.setupBusy = false;
    this.setupMessage = ok
      ? (this.uiLang === 'zh' ? '连接测试通过' : 'Provider test passed')
      : (this.uiLang === 'zh' ? '连接测试未通过，请确认 API Key' : 'Provider test failed');
  }

  private colors(): PiBotColors {
    return resolveColors(this.colorMode);
  }

  private browserLabel(): string {
    const st = this.info.browserState;
    if (st === 'ready') {
      return this.uiLang === 'zh'
        ? `已就绪${this.info.browserVersion ? ` (${this.info.browserVersion})` : ''}`
        : `Ready${this.info.browserVersion ? ` (${this.info.browserVersion})` : ''}`;
    }
    if (st === 'needs_download') return this.uiLang === 'zh' ? '需要下载 Chromium' : 'Needs Chromium download';
    if (st === 'downloading') return this.uiLang === 'zh' ? '正在下载 Chromium…' : 'Downloading Chromium…';
    if (st === 'unavailable') {
      return this.uiLang === 'zh'
        ? `不可用${this.info.browserReason ? ` (${this.info.browserReason})` : ''}`
        : `Unavailable${this.info.browserReason ? ` (${this.info.browserReason})` : ''}`;
    }
    return this.uiLang === 'zh' ? '未上报' : 'Not reported';
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Row() {
          PiBotIcon({
            name: 'chevronLeft',
            iconColor: this.colors().textPrimary,
            iconSize: 20,
            iconStrokeWidth: 2,
          })
        }
        .width(36)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .onClick(() => router.back())

        Text(this.uiLang === 'zh' ? '常驻主机' : 'Resident Host')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors().textPrimary)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 12, right: 16, top: this.statusBarHeightVp + 8, bottom: 10 })

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 8 }) {
            Text(this.uiLang === 'zh' ? '主机状态' : 'Host Status')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().textSecondary)
              .width('100%')

            Column({ space: 10 }) {
              Row() {
                Text(this.uiLang === 'zh' ? '运行模式' : 'Host mode')
                  .fontSize(14.5)
                  .fontColor(this.colors().textPrimary)
                Blank()
                Text(
                  this.info.hostKind === 'resident'
                    ? (this.uiLang === 'zh' ? '常驻大脑 (Headless)' : 'Resident (Headless)')
                    : (this.uiLang === 'zh' ? '桌面端' : 'Desktop'),
                )
                  .fontSize(13.5)
                  .fontColor(this.colors().accent)
              }
              .width('100%')

              Divider().color(this.colors().border)

              Row() {
                Text(this.uiLang === 'zh' ? '初始化配置' : 'Setup status')
                  .fontSize(14.5)
                  .fontColor(this.colors().textPrimary)
                Blank()
                Text(
                  this.info.setupNeeded
                    ? (this.uiLang === 'zh' ? '待配置模型' : 'Setup needed')
                    : (this.uiLang === 'zh' ? '已完成' : 'Ready'),
                )
                  .fontSize(13.5)
                  .fontColor(this.info.setupNeeded ? this.colors().danger : this.colors().textSecondary)
              }
              .width('100%')

              Divider().color(this.colors().border)

              Row() {
                Text(this.uiLang === 'zh' ? 'Bot 浏览器' : 'Bot Browser')
                  .fontSize(14.5)
                  .fontColor(this.colors().textPrimary)
                Blank()
                Text(this.browserLabel())
                  .fontSize(13)
                  .fontColor(this.colors().textSecondary)
              }
              .width('100%')

              Divider().color(this.colors().border)

              Row() {
                Text(this.uiLang === 'zh' ? '沙箱隔离' : 'Sandbox isolation')
                  .fontSize(14.5)
                  .fontColor(this.colors().textPrimary)
                Blank()
                Text(
                  this.info.isolationAvailable
                    ? (this.uiLang === 'zh' ? '可用' : 'Available')
                    : (this.uiLang === 'zh' ? '未启用' : 'Unavailable'),
                )
                  .fontSize(13.5)
                  .fontColor(this.colors().textSecondary)
              }
              .width('100%')
            }
            .width('100%')
            .padding(14)
            .backgroundColor(this.colors().card)
            .borderRadius(18)
          }
          .width('100%')

          Column({ space: 8 }) {
            Text(this.uiLang === 'zh' ? '模型提供商配置' : 'Model Provider Setup')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().textSecondary)
              .width('100%')

            Column({ space: 10 }) {
              if (this.providers.length > 0) {
                Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 6, unit: 1 }, cross: { value: 6, unit: 1 } } }) {
                  ForEach(
                    this.providers,
                    (p: HostProviderView) => {
                      Text(p.configured ? `${p.name} ✓` : p.name)
                        .fontSize(12.5)
                        .fontColor(
                          this.selectedProviderId === p.id ? '#FFFFFF' : this.colors().textPrimary,
                        )
                        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                        .backgroundColor(
                          this.selectedProviderId === p.id ? this.colors().accent : this.colors().bubble,
                        )
                        .borderRadius(14)
                        .onClick(() => {
                          this.selectedProviderId = p.id;
                          this.setupMessage = '';
                        })
                    },
                    (p: HostProviderView) => `${p.id}_${p.configured}_${this.selectedProviderId === p.id}`,
                  )
                }
                .width('100%')

                TextInput({
                  placeholder: this.uiLang === 'zh' ? '输入该提供商的 API Key（仅加密发送到主机）' : 'Enter API Key (sent encrypted to host only)',
                  text: this.apiKeyInput,
                })
                  .type(InputType.Password)
                  .width('100%')
                  .height(40)
                  .backgroundColor(this.colors().bubble)
                  .borderRadius(12)
                  .onChange((val: string) => {
                    this.apiKeyInput = val;
                  })

                Row({ space: 8 }) {
                  Button(this.uiLang === 'zh' ? '保存并刷新模型' : 'Save & refresh')
                    .layoutWeight(1)
                    .height(34)
                    .fontSize(13)
                    .fontColor('#FFFFFF')
                    .backgroundColor(this.colors().accent)
                    .borderRadius(17)
                    .enabled(!this.setupBusy && this.apiKeyInput.trim().length > 0)
                    .onClick(() => this.saveSelectedProviderKey())

                  Button(this.uiLang === 'zh' ? '测试连接' : 'Test')
                    .height(34)
                    .fontSize(13)
                    .fontColor(this.colors().textPrimary)
                    .backgroundColor(this.colors().bubble)
                    .borderRadius(17)
                    .enabled(!this.setupBusy && this.selectedProviderId.length > 0)
                    .onClick(() => this.testSelectedProvider())
                }
                .width('100%')

                if (this.setupMessage.length > 0) {
                  Text(this.setupMessage)
                    .fontSize(12.5)
                    .fontColor(this.colors().textSecondary)
                    .width('100%')
                }
              } else {
                Text(this.uiLang === 'zh' ? '暂无可配置的模型提供商' : 'No providers available')
                  .fontSize(13.5)
                  .fontColor(this.colors().textSecondary)
                  .width('100%')
              }
            }
            .width('100%')
            .padding(14)
            .backgroundColor(this.colors().card)
            .borderRadius(18)
          }
          .width('100%')

          Column({ space: 8 }) {
            Row() {
              Text(this.uiLang === 'zh' ? '外部 Agent' : 'External Agents')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().textSecondary)
              Blank()
              Text(this.uiLang === 'zh' ? '刷新' : 'Refresh')
                .fontSize(12.5)
                .fontColor(this.colors().accent)
                .onClick(() => this.reloadAgents())
            }
            .width('100%')

            if (this.loading) {
              Text(this.uiLang === 'zh' ? '正在读取外部 Agent 列表…' : 'Loading external agents…')
                .fontSize(13.5)
                .fontColor(this.colors().textSecondary)
                .width('100%')
                .padding(14)
                .backgroundColor(this.colors().card)
                .borderRadius(18)
            } else if (this.agents.length === 0) {
              Text(this.uiLang === 'zh' ? '未检测到已配置的外部 Agent' : 'No external agents configured')
                .fontSize(13.5)
                .fontColor(this.colors().textSecondary)
                .width('100%')
                .padding(14)
                .backgroundColor(this.colors().card)
                .borderRadius(18)
            } else {
              Column({ space: 10 }) {
                ForEach(
                  this.agents,
                  (agent: ResidentAgentView) => {
                    Row() {
                      Text(agent.name)
                        .fontSize(14.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.colors().textPrimary)
                        .layoutWeight(1)
                      Text(agent.status)
                        .fontSize(12.5)
                        .fontColor(agent.installed ? this.colors().accent : this.colors().textSecondary)
                    }
                    .width('100%')
                  },
                  (agent: ResidentAgentView) => `${agent.id}_${agent.status}`,
                )
              }
              .width('100%')
              .padding(14)
              .backgroundColor(this.colors().card)
              .borderRadius(18)
            }
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 40 })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().bg)
  }
}
