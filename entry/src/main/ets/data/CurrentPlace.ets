import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { geoLocationManager } from '@kit.LocationKit';
import { Place } from '../model/Notebook';

export async function currentPlace(context: common.UIAbilityContext, precise: boolean = false): Promise<Place | null> {
  const manager = abilityAccessCtrl.createAtManager();
  const permissions: Permissions[] = precise ? ['ohos.permission.APPROXIMATELY_LOCATION', 'ohos.permission.LOCATION'] :
    ['ohos.permission.APPROXIMATELY_LOCATION'];
  const permission = await manager.requestPermissionsFromUser(context, permissions);
  if (permission.authResults[0] !== abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
    return null;
  }
  const position = await geoLocationManager.getCurrentLocation({
    priority: precise && permission.authResults[1] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED ?
      geoLocationManager.LocationRequestPriority.ACCURACY : geoLocationManager.LocationRequestPriority.LOW_POWER,
    timeoutMs: 8000
  });
  return { name: '', lat: position.latitude, lon: position.longitude };
}
