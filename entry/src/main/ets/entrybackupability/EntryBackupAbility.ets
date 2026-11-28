import { hilog } from '@kit.PerformanceAnalysisKit';
import { BackupExtensionAbility, BundleVersion } from '@kit.CoreFileKit';

/** 系统的「云备份 / 换机克隆」入口：配方与偏好都在应用沙箱里，随沙箱整体备份即可。 */
export default class EntryBackupAbility extends BackupExtensionAbility {
  async onBackup(): Promise<void> {
    hilog.info(0x0001, 'CozyBackup', 'onBackup');
  }

  async onRestore(bundleVersion: BundleVersion): Promise<void> {
    hilog.info(0x0001, 'CozyBackup', 'onRestore %{public}s', JSON.stringify(bundleVersion));
  }
}
