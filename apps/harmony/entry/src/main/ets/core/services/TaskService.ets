import { hilog } from '@kit.PerformanceAnalysisKit';
import { RoutineCheckEntryView, TaskRunView } from '../model/ViewModels';
import { t } from '../I18n';
import {
  RawRoutineRun,
  RawRoutineSummary,
  RoutineRunNowParams,
  RoutinesHistoryParams,
  RoutinesPauseAllParams,
} from '../model/RpcTypes';
import { StoreContext } from './StoreContext';

interface RawRoutineListItem {
  id?: string;
  botId?: string;
  name?: string;
  enabled?: boolean;
  check?: Object;
}

interface RawRoutineCheckSummary {
  totalChecks?: number;
  skippedChecks?: number;
  triggeredChecks?: number;
  lastErrorCode?: string;
  lastErrorMessage?: string;
  failureNoticeActive?: boolean;
}

interface RawRoutineCheckAccessResult {
  status?: string;
}

interface RoutineCheckSummaryParams {
  id: string;
}

interface RoutineCheckAccessParams {
  botId: string;
  routineId: string;
}

interface RoutineCheckNowParams {
  id: string;
  wakeOnChange: boolean;
}

interface RoutineSetEnabledParams {
  id: string;
  enabled: boolean;
}

export class TaskService {
  private readonly ctx: StoreContext;

  constructor(ctx: StoreContext) {
    this.ctx = ctx;
  }

  private mapRoutineStatus(
    raw?: string,
  ): 'queued' | 'running' | 'paused' | 'waiting_approval' | 'completed' | 'failed' | 'stopped' {
    if (raw === 'queued') return 'queued';
    if (raw === 'running') return 'running';
    if (raw === 'waiting') return 'waiting_approval';
    if (raw === 'done' || raw === 'completed') return 'completed';
    if (raw === 'failed' || raw === 'error' || raw === 'timeout') return 'failed';
    if (raw === 'stopped' || raw === 'cancelled' || raw === 'aborted') return 'stopped';
    return 'completed';
  }

  async refreshTasks(): Promise<void> {
    if (!this.ctx.session) return;
    const fromIso = new Date(Date.now() - 3 * 24 * 3600 * 1000).toISOString();
    try {
      const histParams: RoutinesHistoryParams = { from: fromIso, limit: 100 };
      const histRaw = await this.ctx.session.callJson('routines.history', JSON.stringify(histParams));
      const rows = JSON.parse(histRaw) as Array<RawRoutineRun>;
      if (Array.isArray(rows)) {
        this.ctx.tasks = rows.map((r): TaskRunView => {
          const st = this.mapRoutineStatus(r.status);
          return {
            id: r.id,
            routineId: r.routineId,
            kind: 'routine',
            title: r.taskName ?? r.routineName ?? r.title ?? '',
            botName: r.bot?.name ?? r.botName ?? 'Pi',
            status: st,
            progressText: r.errorMessage ?? '',
            progressPercent: st === 'completed' ? 100 : st === 'running' ? 60 : 0,
            createdAt: r.startedAt ?? r.scheduledFor ?? r.createdAt ?? new Date().toISOString(),
            finishedAt: r.finishedAt,
          };
        });
      }
    } catch (err) {
      hilog.warn(0x0000, 'PiBotLink', 'routines.history.failed %{public}s', String(err));
    }

    try {
      const sumRaw = await this.ctx.session.callJson('routines.summary');
      const summary = JSON.parse(sumRaw) as RawRoutineSummary;
      this.ctx.routinesPausedUntil = summary.pausedUntil ?? null;
      this.ctx.nextRoutineName = summary.next?.name ?? '';
      this.ctx.nextRoutineAt = summary.next?.at ?? '';
    } catch (err) {
      hilog.warn(0x0000, 'PiBotLink', 'routines.summary.failed %{public}s', String(err));
    }

    // Aligned with v0.2.2 (1bb87d38, 2e0c46da, 2e653998): load check-first routine stats
    // and check whether any failing check can be fixed with one-tap access grant.
    await this.refreshRoutineChecks();

    hilog.info(
      0x0000,
      'PiBotLink',
      'tasks.refreshed runs=%{public}d checks=%{public}d paused=%{public}s',
      this.ctx.tasks.length,
      this.ctx.routineChecks.length,
      this.ctx.routinesPausedUntil ? 'yes' : 'no',
    );
    this.ctx.notify();
  }

  private async refreshRoutineChecks(): Promise<void> {
    const session = this.ctx.session;
    if (!session) return;
    try {
      const listRaw = await session.callJson('routines.list', JSON.stringify({}));
      const routines = JSON.parse(listRaw) as Array<RawRoutineListItem>;
      if (!Array.isArray(routines)) return;
      const entries: Array<RoutineCheckEntryView> = [];
      for (const r of routines) {
        if (!r.id || !r.check) continue;
        try {
          const sumParams: RoutineCheckSummaryParams = { id: r.id };
          const sumRaw = await session.callJson('routines.checkSummary', JSON.stringify(sumParams));
          const sum = JSON.parse(sumRaw) as RawRoutineCheckSummary;
          let canAllowAccess = false;
          if (sum.failureNoticeActive && r.botId) {
            try {
              const accParams: RoutineCheckAccessParams = { botId: r.botId, routineId: r.id };
              const accRaw = await session.callJson('routines.checkAccess', JSON.stringify(accParams));
              const acc = JSON.parse(accRaw) as RawRoutineCheckAccessResult;
              canAllowAccess = acc.status === 'confirm';
            } catch {
              // Older desktops without routines.checkAccess simply offer no allow button.
            }
          }
          const matchedBot = r.botId
            ? this.ctx.conversations.find((c) => c.kind === 'bot' && c.id === r.botId)
            : undefined;
          entries.push({
            routineId: r.id,
            botId: r.botId ?? '',
            botName: matchedBot?.name ?? 'Pi',
            name: r.name ?? '',
            enabled: r.enabled !== false,
            totalChecks: sum.totalChecks ?? 0,
            skippedChecks: sum.skippedChecks ?? 0,
            triggeredChecks: sum.triggeredChecks ?? 0,
            lastErrorCode: sum.lastErrorCode,
            lastErrorMessage: sum.lastErrorMessage,
            failureNoticeActive: sum.failureNoticeActive === true,
            canAllowAccess,
          });
        } catch {
          // Ignore routines without check summary support.
        }
      }
      this.ctx.routineChecks = entries;
    } catch {
      // Older desktops may not expose routines.list / checkSummary.
    }
  }

  async retryRoutineCheck(routineId: string): Promise<void> {
    if (!this.ctx.session || !routineId) return;
    const params: RoutineCheckNowParams = { id: routineId, wakeOnChange: true };
    try {
      await this.ctx.session.callJson('routines.checkNow', JSON.stringify(params));
      await this.refreshTasks();
    } catch (err) {
      hilog.warn(0x0000, 'PiBotLink', 'routines.checkNow.failed %{public}s', String(err));
    }
  }

  async allowRoutineCheckAccess(routineId: string): Promise<boolean> {
    if (!this.ctx.session || !routineId) return false;
    const auth = await this.ctx.userAuth.authenticate(t('unlockCheckAccess'));
    if (!auth.verified) return false;
    try {
      const grantParams: RoutineCheckSummaryParams = { id: routineId };
      await this.ctx.session.callJson('routines.checkAccess.grant', JSON.stringify(grantParams));
      const checkParams: RoutineCheckNowParams = { id: routineId, wakeOnChange: true };
      await this.ctx.session.callJson('routines.checkNow', JSON.stringify(checkParams));
      await this.refreshTasks();
      return true;
    } catch (err) {
      hilog.warn(0x0000, 'PiBotLink', 'routines.checkAccess.grant.failed %{public}s', String(err));
      return false;
    }
  }

  async pauseRoutine(routineId: string): Promise<void> {
    await this.setRoutineEnabled(routineId, false);
  }

  async setRoutineEnabled(routineId: string, enabled: boolean): Promise<void> {
    if (!this.ctx.session || !routineId) return;
    const params: RoutineSetEnabledParams = { id: routineId, enabled };
    try {
      await this.ctx.session.callJson('routines.setEnabled', JSON.stringify(params));
      await this.refreshTasks();
    } catch (err) {
      hilog.warn(0x0000, 'PiBotLink', 'routines.setEnabled.failed %{public}s', String(err));
    }
  }

  async runRoutineNow(routineId: string): Promise<void> {
    if (!this.ctx.session || !routineId) return;
    const params: RoutineRunNowParams = { id: routineId };
    try {
      await this.ctx.session.callJson('routines.runNow', JSON.stringify(params));
      await this.refreshTasks();
    } catch (err) {
      hilog.warn(0x0000, 'PiBotLink', 'routines.runNow.failed %{public}s', String(err));
    }
  }

  async pauseAllRoutines(hours: number): Promise<void> {
    if (!this.ctx.session) return;
    const until = new Date(Date.now() + hours * 3600 * 1000).toISOString();
    const params: RoutinesPauseAllParams = { until };
    try {
      await this.ctx.session.callJson('routines.pauseAll', JSON.stringify(params));
      await this.refreshTasks();
    } catch (err) {
      hilog.warn(0x0000, 'PiBotLink', 'routines.pauseAll.failed %{public}s', String(err));
    }
  }

  async resumeAllRoutines(): Promise<void> {
    if (!this.ctx.session) return;
    try {
      await this.ctx.session.callJson('routines.resumeAll');
      await this.refreshTasks();
    } catch (err) {
      hilog.warn(0x0000, 'PiBotLink', 'routines.resumeAll.failed %{public}s', String(err));
    }
  }

}
