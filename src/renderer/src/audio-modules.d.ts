/// <reference types="vite/client" />

declare module 'signalsmith-stretch' {
  interface StretchNode extends AudioWorkletNode {
    addBuffers(channels: Float32Array[]): Promise<number>
    start(when: number, offset: number, duration: undefined, rate: number): Promise<void>
  }
  const createStretch: {
    (context: BaseAudioContext): Promise<StretchNode>
    moduleUrl: string
  }
  export default createStretch
}
