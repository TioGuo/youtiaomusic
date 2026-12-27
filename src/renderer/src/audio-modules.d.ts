/// <reference types="vite/client" />

declare module 'signalsmith-stretch' {
  interface StretchSchedule {
    output?: number
    active?: boolean
    input?: number
    rate?: number
    semitones?: number
  }
  interface StretchNode extends AudioWorkletNode {
    addBuffers(channels: Float32Array[]): Promise<number>
    schedule(options: StretchSchedule): Promise<void>
    start(when: number, offset: number, duration: undefined, rate: number): Promise<void>
  }
  const createStretch: {
    (context: BaseAudioContext): Promise<StretchNode>
    moduleUrl: string
  }
  export default createStretch
}
