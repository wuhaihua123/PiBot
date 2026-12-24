import { ConfigurationConstant } from '@kit.AbilityKit';
import { PiBotStore } from '../../core/PiBotStore';
import { ApprovalView } from '../../core/model/ViewModels';
import { PiBotColors, resolveColors } from '../../core/ThemeTokens';
import { t } from '../../core/I18n';
import { PiBotIcon } from '../PiBotIcon';

@Component
export struct ChatInlineApprovalCard {
  @StorageProp('colorMode') colorMode: ConfigurationConstant.ColorMode =
    ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
  @Prop approval: ApprovalView = {
    id: '',
    botId: '',
    botName: '',
    actionTitle: '',
    summary: '',
    riskLevel: 'standard',
    desktopOnly: false,
    rememberable: false,
    allowRunAvailable: false,
    preauthorizeAvailable: false,
    windowsConsentOffer: false,
    policySteps: [],
    createdAt: '',
  };

  @State selectedPerms: Array<string> = [];
  @State outsideScope: 'once' | 'kind' | 'conversation' = 'once';
  @State answeredState: '' | 'allowed' | 'denied' = '';

  onToast?: (msg: string) => void;

  aboutToAppear(): void {
    if (this.approval.preflightPermissions && this.approval.preflightPermissions.length > 0) {
      this.selectedPerms = this.approval.preflightPermissions.slice();
    }
    const existing = PiBotStore.get().answeredOnPhoneById.get(this.approval.id);
    if (existing) {
      this.answeredState = existing;
    }
  }

  private togglePreflightPerm(perm: string): void {
    if (this.selectedPerms.includes(perm)) {
      this.selectedPerms = this.selectedPerms.filter((p) => p !== perm);
    } else {
      this.selectedPerms = [...this.selectedPerms, perm];
    }
  }

  private colors(): PiBotColors {
    return resolveColors(this.colorMode);
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        PiBotIcon({
          name: 'shield',
          iconColor:
            this.approval.riskLevel === 'dangerous'
              ? this.colors().danger
              : this.colors().approvalsTint.ink,
          iconSize: 16,
          iconStrokeWidth: 2,
        })
        Text(this.approval.actionTitle)
          .fontSize(14.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors().textPrimary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.approval.riskLevel === 'dangerous' ? t('highRiskBadge') : t('pendingApprovalBadge'))
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(
            this.approval.riskLevel === 'dangerous'
              ? this.colors().danger
              : this.colors().approvalsTint.ink,
          )
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(8)
          .backgroundColor(
            this.approval.riskLevel === 'dangerous'
              ? this.colors().dangerBg
              : this.colors().approvalsTint.washTop,
          )
      }
      .width('100%')

      if (this.approval.summary.length > 0) {
        Text(this.approval.summary)
          .fontSize(13)
          .lineHeight(18)
          .fontColor(this.colors().textSecondary)
          .width('100%')
      }

      if (this.approval.preflightPermissions && this.approval.preflightPermissions.length > 0 && !this.answeredState) {
        Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 6, unit: 1 }, cross: { value: 6, unit: 1 } } }) {
          ForEach(
            this.approval.preflightPermissions,
            (perm: string) => {
              Text(this.selectedPerms.includes(perm) ? `✓ ${perm}` : perm)
                .fontSize(12)
                .fontColor(this.selectedPerms.includes(perm) ? '#FFFFFF' : this.colors().textSecondary)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .backgroundColor(this.selectedPerms.includes(perm) ? this.colors().accent : this.colors().bubble)
                .borderRadius(10)
                .onClick(() => this.togglePreflightPerm(perm))
            },
            (perm: string) => `${perm}_${this.selectedPerms.includes(perm)}`,
          )
        }
        .width('100%')
      }

      if (this.approval.outsideSandbox && !this.answeredState) {
        Row({ space: 6 }) {
          Text('沙箱外授权：')
            .fontSize(12)
            .fontColor(this.colors().textSecondary)
          ForEach(
            ['once', 'kind', 'conversation'] as Array<'once' | 'kind' | 'conversation'>,
            (scope: 'once' | 'kind' | 'conversation') => {
              Text(scope === 'once' ? '仅此次' : scope === 'kind' ? '同类命令' : '本会话')
                .fontSize(11.5)
                .fontColor(this.outsideScope === scope ? '#FFFFFF' : this.colors().textPrimary)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .backgroundColor(this.outsideScope === scope ? this.colors().accent : this.colors().bubble)
                .borderRadius(10)
                .onClick(() => {
                  this.outsideScope = scope;
                })
            },
            (scope: string) => `${scope}_${this.outsideScope === scope}`,
          )
        }
        .width('100%')
      }

      if (this.answeredState) {
        Text(this.answeredState === 'allowed' ? '已在本机允许' : '已在本机拒绝')
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.answeredState === 'allowed' ? this.colors().ok : this.colors().danger)
          .width('100%')
      } else if (this.approval.desktopOnly) {
        Text(t('desktopOnlyActionHint'))
          .fontSize(12)
          .fontColor(this.colors().textSecondary)
          .width('100%')
      } else {
        Row({ space: 8 }) {
          Button(t('denyBtn'))
            .layoutWeight(1)
            .height(34)
            .fontSize(13)
            .backgroundColor(this.colors().dangerBg)
            .fontColor(this.colors().danger)
            .borderRadius(17)
            .onClick(async () => {
              const ok = await PiBotStore.get().decideApproval(this.approval, 'deny');
              if (ok) {
                this.answeredState = 'denied';
                if (this.onToast) this.onToast(t('toastDenied'));
              }
            })
          Button(t('allowBtn'))
            .layoutWeight(1)
            .height(34)
            .fontSize(13)
            .backgroundColor(this.colors().ok)
            .fontColor(this.colors().onTone)
            .borderRadius(17)
            .onClick(async () => {
              const ok = await PiBotStore.get().decideApproval(this.approval, 'allow', {
                selectedPermissions: this.selectedPerms.length > 0 ? this.selectedPerms : undefined,
                outsideSandboxScope: this.approval.outsideSandbox ? this.outsideScope : undefined,
              });
              if (ok) {
                this.answeredState = 'allowed';
                if (this.onToast) this.onToast(t('toastAllowed'));
              }
            })
          if (this.approval.rememberable) {
            Button(t('alwaysAllowBtn'))
              .layoutWeight(1)
              .height(34)
              .fontSize(12.5)
              .backgroundColor(this.colors().bubble)
              .fontColor(this.colors().textPrimary)
              .borderRadius(17)
              .onClick(async () => {
                const ok = await PiBotStore.get().decideApproval(this.approval, 'allow_remember', {
                  selectedPermissions: this.selectedPerms.length > 0 ? this.selectedPerms : undefined,
                  outsideSandboxScope: this.approval.outsideSandbox ? this.outsideScope : undefined,
                });
                if (ok) {
                  this.answeredState = 'allowed';
                  if (this.onToast) this.onToast(t('toastAlwaysAllowed'));
                }
              })
          }
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(14)
    .borderRadius(16)
    .backgroundColor(this.colors().card)
    .border({
      width: 1,
      color:
        this.approval.riskLevel === 'dangerous'
          ? this.colors().danger
          : this.colors().approvalsTint.fill,
    })
    .shadow({ radius: 8, color: this.colors().shadowColor, offsetY: 2 })
  }
}
