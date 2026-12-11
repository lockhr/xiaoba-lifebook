import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { BACKUP_BYTE_LIMIT, Backup, dayKey, decodeBackup } from '../model/Notebook';
import { validateBackupPhotos } from './PhotoCopies';

export async function exportFile(context: common.UIAbilityContext, content: string): Promise<boolean> {
  const bytes = util.TextEncoder.create('utf-8').encodeInto(content);
  if (bytes.length > BACKUP_BYTE_LIMIT) {
    throw new Error('备份文件超过 64 MB');
  }
  const options = new picker.DocumentSaveOptions();
  const stamp = new Date().getTime();
  options.newFileNames = ['小八的生活本-' + dayKey() + '-' + stamp.toString() + '.json'];
  const uris = await new picker.DocumentViewPicker(context).save(options);
  if (uris.length === 0) {
    return false;
  }
  const file = await fileIo.open(uris[0], fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
  try {
    const written = await fileIo.write(file.fd, bytes.buffer);
    if (written !== bytes.length) {
      throw new Error('备份尚未完整写入');
    }
    await fileIo.fsync(file.fd);
  } finally {
    await fileIo.close(file);
  }
  return true;
}

export async function importFile(context: common.UIAbilityContext): Promise<Backup | null> {
  const options = new picker.DocumentSelectOptions();
  options.maxSelectNumber = 1;
  const uris = await new picker.DocumentViewPicker(context).select(options);
  if (uris.length === 0) {
    return null;
  }
  const file = await fileIo.open(uris[0], fileIo.OpenMode.READ_ONLY);
  try {
    const stat = await fileIo.stat(file.fd);
    if (stat.size <= 0 || stat.size > BACKUP_BYTE_LIMIT) {
      throw new Error('文件为空或超过 64 MB');
    }
    const content = new ArrayBuffer(stat.size);
    const read = await fileIo.read(file.fd, content);
    if (read !== stat.size) {
      throw new Error('备份文件读取不完整');
    }
    const decoder = util.TextDecoder.create('utf-8', { fatal: true });
    const backup = decodeBackup(decoder.decodeToString(new Uint8Array(content)));
    await validateBackupPhotos(backup.photos ?? []);
    return backup;
  } finally {
    await fileIo.close(file);
  }
}
