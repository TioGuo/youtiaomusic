export const start: () => boolean
export const poll: () => number
export const stop: () => ArrayBuffer
export const stemAvailable: () => boolean
export const separateStemWav: (
  modelPath: string,
  pcm44kStereo: ArrayBuffer,
  vocalFadeSec: number,
  outWavPath: string
) => Promise<string>
