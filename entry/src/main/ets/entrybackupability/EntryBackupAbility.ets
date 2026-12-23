import { BackupExtensionAbility, BundleVersion } from '@kit.CoreFileKit';

export default class EntryBackupAbility extends BackupExtensionAbility {
  async onBackup(): Promise<void> {
    // 首版无本地用户数据需备份（凭据在 Asset Store，不随备份走）
  }

  async onRestore(bundleVersion: BundleVersion): Promise<void> {
  }
}
