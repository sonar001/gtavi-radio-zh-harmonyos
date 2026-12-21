import { audio } from '@kit.AudioKit'
import { taskpool } from '@kit.ArkTS'
import { listen, closeLive } from 'libradio.so'

export interface Match { lib: number; id: number; pos: number; level: number; cost: number; votes: number }

@Concurrent
function step(paths: string, block: ArrayBuffer): string {
  return listen(paths, block)
}

export class Microphone {
  private capturer?: audio.AudioCapturer
  private active: boolean = false
  private buffer: Uint8Array = new Uint8Array(48000)
  private used: number = 0
  private pending?: Promise<void>
  private queue: ArrayBuffer[] = []
  private paths: string = ''
  private resetNeeded: boolean = false
  private dropped: number = 0
  private merged: number = 0

  diagnostics(): string {
    return '队列 ' + this.queue.length + ' · 合并 ' + this.merged + ' · 丢块 ' + this.dropped
  }
  private result: (match: Match) => Promise<void>
  private fail: (message: string) => void

  constructor(result: (match: Match) => Promise<void>, fail: (message: string) => void) {
    this.result = result
    this.fail = fail
  }

  async start(paths: string): Promise<void> {
    this.active = true
    this.paths = paths
    const input = await audio.createAudioCapturer({
      streamInfo: {
        samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_48000,
        channels: audio.AudioChannel.CHANNEL_1,
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
        encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
      },
      capturerInfo: { source: audio.SourceType.SOURCE_TYPE_MIC, capturerFlags: 0 }
    })
    if (!this.active) {
      await input.release()
      return
    }
    this.capturer = input
    input.on('readData', (data: ArrayBuffer) => { this.push(new Uint8Array(data)) })
    input.on('audioInterrupt', (event: audio.InterruptEvent) => {
      if (event.hintType === audio.InterruptHint.INTERRUPT_HINT_PAUSE ||
        event.hintType === audio.InterruptHint.INTERRUPT_HINT_STOP) {
        this.fail('麦克风已被中断，请重新监听')
      }
    })
    await input.start()
  }

  private push(data: Uint8Array): void {
    let offset = 0
    while (this.active && offset < data.length) {
      const n = Math.min(data.length - offset, this.buffer.length - this.used)
      this.buffer.set(data.subarray(offset, offset + n), this.used)
      this.used += n
      offset += n
      if (this.used === this.buffer.length) {
        if (this.queue.length === 6) {
          this.queue.shift()
          this.dropped++
          this.resetNeeded = true
        }
        this.queue.push(this.buffer.buffer as ArrayBuffer)
        this.buffer = new Uint8Array(48000)
        this.used = 0
        if (!this.pending) this.pending = this.drain()
      }
    }
  }

  private async drain(): Promise<void> {
    try {
      while (this.active && this.queue.length) {
        // Catch up by feeding contiguous PCM together, without losing the previous window.
        if (this.resetNeeded) {
          closeLive()
          this.resetNeeded = false
        }
        let block = this.queue.shift()!
        if (this.queue.length >= 2) {
          const extra = this.queue.length >= 3 ? 2 : 1
          const joined = new Uint8Array(block.byteLength * (1 + extra))
          joined.set(new Uint8Array(block))
          for (let i = 1; i <= extra; i++) {
            joined.set(new Uint8Array(this.queue.shift()!), i * block.byteLength)
          }
          this.merged += extra
          block = joined.buffer as ArrayBuffer
        }
        const raw = await taskpool.execute(step, this.paths, block) as string
        if (this.active) await this.result(JSON.parse(raw) as Match)
      }
    } catch (err) {
      if (this.active) this.fail((err as Error).message || '识别失败')
    } finally {
      this.pending = undefined
    }
  }

  async stop(): Promise<void> {
    this.active = false
    this.queue = []
    const input = this.capturer
    this.capturer = undefined
    try {
      if (input) await input.release()
    } finally {
      await this.pending
      closeLive()
    }
  }
}
