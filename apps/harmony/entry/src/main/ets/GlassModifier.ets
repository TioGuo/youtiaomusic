import { uiMaterial } from '@kit.ArkUI'
import { deviceInfo } from '@kit.BasicServicesKit'

let cachedImmersiveSupport: boolean | null = null

export function supportsNativeLiquidGlass(): boolean {
  if (cachedImmersiveSupport !== null) return cachedImmersiveSupport
  try {
    cachedImmersiveSupport = deviceInfo.sdkApiVersion >= 26 && uiMaterial.isImmersiveMaterialSupported()
  } catch {
    cachedImmersiveSupport = false
  }
  return cachedImmersiveSupport
}

export class LiquidGlassModifier implements AttributeModifier<CommonAttribute> {
  private tintColor: string
  private lightColor: string
  private borderColor: string
  private blurRadius: number
  private interactive: boolean
  private thin: boolean

  constructor(
    tintColor: string = '#66241C28',
    lightColor: string = '#55FFFFFF',
    borderColor: string = '#36FFFFFF',
    blurRadius: number = 38,
    interactive: boolean = true,
    thin: boolean = true
  ) {
    this.tintColor = tintColor
    this.lightColor = lightColor
    this.borderColor = borderColor
    this.blurRadius = blurRadius
    this.interactive = interactive
    this.thin = thin
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    if (supportsNativeLiquidGlass()) {
      try {
        const material = new uiMaterial.ImmersiveMaterial({
          style: this.thin ? uiMaterial.ImmersiveStyle.THIN : uiMaterial.ImmersiveStyle.REGULAR,
          materialColor: this.tintColor,
          applyShadow: true,
          interactive: this.interactive,
          lightEffect: { color: this.lightColor }
        })
        instance.systemMaterial(material)
        return
      } catch {
        // Fall through to ArkUI backgroundEffect glass when immersive material is unavailable.
      }
    }

    instance
      .backgroundEffect({
        radius: this.blurRadius,
        saturation: 1.55,
        brightness: 1.08,
        color: this.tintColor,
        adaptiveColor: AdaptiveColor.AVERAGE
      })
      .border({ width: 0.9, color: this.borderColor })
      .shadow({
        radius: 26,
        color: '#6B000000',
        offsetX: 0,
        offsetY: 10
      })
  }
}
