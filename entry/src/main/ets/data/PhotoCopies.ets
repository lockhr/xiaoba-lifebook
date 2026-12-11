import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { camera, cameraPicker } from '@kit.CameraKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { PhotoAsset, PHOTO_BYTE_LIMIT, PHOTO_EDGE_LIMIT } from '../model/Notebook';

export interface SelectedPhotos {
  assets: PhotoAsset[];
  skipped: number;
}

const BASE64 = new util.Base64Helper();

export async function selectPhotos(count: number): Promise<SelectedPhotos> {
  const options = new photoAccessHelper.PhotoSelectOptions();
  options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
  options.maxSelectNumber = count;
  const result = await new photoAccessHelper.PhotoViewPicker().select(options);
  const assets: PhotoAsset[] = [];
  let skipped = 0;
  for (const uri of result.photoUris.slice(0, count)) {
    try {
      assets.push(await copyPhoto(uri));
    } catch {
      skipped++;
    }
  }
  return { assets: assets, skipped: skipped };
}

export async function capturePhoto(context: common.UIAbilityContext): Promise<PhotoAsset | undefined> {
  const path = context.cacheDir + '/capture-' + util.generateRandomUUID() + '.jpg';
  const file = await fileIo.open(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE);
  try {
    await fileIo.close(file);
    const profile: cameraPicker.PickerProfile = {
      cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK, saveUri: fileUri.getUriFromPath(path)
    };
    const result = await cameraPicker.pick(context, [cameraPicker.PickerMediaType.PHOTO], profile);
    if (result.resultCode !== 0) {
      return undefined;
    }
    return await copyPhoto(path);
  } finally {
    try {
      await fileIo.unlink(path);
    } catch {
      // The operating system can clear unused cache files.
    }
  }
}

export function photoSource(asset: PhotoAsset): string {
  return 'data:image/jpeg;base64,' + asset.jpeg;
}

async function copyPhoto(uri: string): Promise<PhotoAsset> {
  const file = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
  let source: image.ImageSource | undefined;
  let pixels: image.PixelMap | undefined;
  let packer: image.ImagePacker | undefined;
  try {
    source = image.createImageSource(file.fd);
    if (!source) {
      throw new Error('无法打开这张照片');
    }
    const size = (await source.getImageInfo()).size;
    if (size.width < 1 || size.height < 1 || size.width * size.height > 120000000) {
      throw new Error('照片尺寸不受支持');
    }
    const ratio = Math.min(1, PHOTO_EDGE_LIMIT / Math.max(size.width, size.height));
    let orientation = '';
    try {
      orientation = await source.getImageProperty(image.PropertyKey.ORIENTATION);
    } catch {
      // Photos without orientation metadata use their stored pixel order.
    }
    pixels = await source.createPixelMap({
      editable: true,
      desiredSize: { width: Math.max(1, Math.floor(size.width * ratio)), height: Math.max(1, Math.floor(size.height * ratio)) }
    });
    await orientPhoto(pixels, orientation);
    packer = image.createImagePacker();
    for (const quality of [84, 68, 50]) {
      const jpeg = await packer.packing(pixels, { format: 'image/jpeg', quality: quality });
      if (jpeg.byteLength > 0 && jpeg.byteLength <= PHOTO_BYTE_LIMIT) {
        return { id: util.generateRandomUUID(), jpeg: BASE64.encodeToStringSync(new Uint8Array(jpeg)) };
      }
    }
    await pixels.scale(0.65, 0.65);
    const jpeg = await packer.packing(pixels, { format: 'image/jpeg', quality: 55 });
    if (jpeg.byteLength <= 0 || jpeg.byteLength > PHOTO_BYTE_LIMIT) {
      throw new Error('照片副本过大');
    }
    return { id: util.generateRandomUUID(), jpeg: BASE64.encodeToStringSync(new Uint8Array(jpeg)) };
  } finally {
    try {
      await packer?.release();
    } finally {
      try {
        await pixels?.release();
      } finally {
        try {
          await source?.release();
        } finally {
          await fileIo.close(file);
        }
      }
    }
  }
}

async function orientPhoto(pixels: image.PixelMap, orientation: string): Promise<void> {
  switch (orientation) {
    case '2':
    case 'Top-right':
      await pixels.flip(true, false);
      break;
    case '3':
    case 'Bottom-right':
      await pixels.rotate(180);
      break;
    case '4':
    case 'Bottom-left':
      await pixels.flip(false, true);
      break;
    case '5':
    case 'Left-top':
      await pixels.flip(true, false);
      await pixels.rotate(270);
      break;
    case '6':
    case 'Right-top':
      await pixels.rotate(90);
      break;
    case '7':
    case 'Right-bottom':
      await pixels.flip(true, false);
      await pixels.rotate(90);
      break;
    case '8':
    case 'Left-bottom':
      await pixels.rotate(270);
      break;
  }
}

export async function validateBackupPhotos(assets: PhotoAsset[]): Promise<void> {
  for (const asset of assets) {
    const bytes = BASE64.decodeSync(asset.jpeg);
    if (bytes.length < 4 || bytes[bytes.length - 2] !== 0xff || bytes[bytes.length - 1] !== 0xd9) {
      throw new Error('备份包含不完整的照片');
    }
    const source = image.createImageSource(bytes.buffer);
    if (!source) {
      throw new Error('备份包含无法打开的照片');
    }
    try {
      const size = (await source.getImageInfo()).size;
      if (size.width < 1 || size.height < 1 || Math.max(size.width, size.height) > PHOTO_EDGE_LIMIT) {
        throw new Error('备份中的照片尺寸不受支持');
      }
      const ratio = Math.min(1, 64 / Math.max(size.width, size.height));
      const pixels = await source.createPixelMap({
        desiredSize: { width: Math.max(1, Math.floor(size.width * ratio)), height: Math.max(1, Math.floor(size.height * ratio)) }
      });
      await pixels.release();
    } finally {
      await source.release();
    }
  }
}
