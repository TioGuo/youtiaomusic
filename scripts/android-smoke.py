'''Exercise the guest recognition flow on a clean Android CI emulator.'''
import math
import re
import struct
import subprocess
import time
import wave
import xml.etree.ElementTree as ET
from pathlib import Path


def adb(*args):
  return subprocess.check_output(['adb', *args], timeout=30)


def screen(name):
  Path(name + '.png').write_bytes(adb('exec-out', 'screencap', '-p'))


def layout():
  adb('shell', 'uiautomator', 'dump', '/sdcard/screen.xml')
  return ET.fromstring(adb('exec-out', 'cat', '/sdcard/screen.xml'))


def find(root, label):
  return next((node for node in root.iter('node')
               if label in (node.get('text'), node.get('content-desc'))), None)


def tap(root, label):
  node = find(root, label)
  if node is None:
    raise RuntimeError('Missing control: ' + label)
  x, y, right, bottom = map(int, re.findall(r'\d+', node.get('bounds')))
  adb('shell', 'input', 'tap', str((x + right) // 2), str((y + bottom) // 2))
  time.sleep(2)


def prepare_sample():
  # A changing tone creates a fingerprint without carrying a music recording.
  with wave.open('chirp.wav', 'wb') as out:
    out.setparams((1, 2, 16000, 0, 'NONE', 'not compressed'))
    out.writeframes(b''.join(struct.pack('<h', int(12000 * math.sin(i * (0.05 + i * 1e-6))))
                             for i in range(16000 * 13)))
  path = '/sdcard/Download/chirp.wav'
  adb('push', 'chirp.wav', path)
  adb('shell', 'am', 'broadcast', '-a', 'android.intent.action.MEDIA_SCANNER_SCAN_FILE',
      '-d', 'file://' + path)


def check():
  prepare_sample()
  home = layout()
  if find(home, '重试') is not None:
    screen('before-retry')
    tap(home, '重试')
    time.sleep(8)
    home = layout()
  screen('home')
  if find(home, '重试') is not None:
    print('::warning::Guest recommendations were unavailable after retry')
  tap(home, '听歌识曲')
  dialog = layout()
  screen('recognition')
  for label in ['系统声音', '麦克风', '本地文件']:
    if find(dialog, label) is None:
      raise RuntimeError('Missing recognition source: ' + label)
  tap(dialog, '本地文件')
  picker = layout()
  if find(picker, 'chirp.wav') is None:
    if find(picker, 'Downloads') is None:
      tap(picker, 'Show roots')
      picker = layout()
    tap(picker, 'Downloads')
    picker = layout()
  tap(picker, 'chirp.wav')
  for _ in range(15):
    result = layout()
    if find(result, '没有找到匹配，请换一段试试') is not None:
      screen('match-response')
      print('The synthetic WAV was decoded and the service returned no match.')
      return
    # The launcher and dialog title also say 听歌识曲. Only matches populate the search field.
    if any(node.get('class') == 'android.widget.EditText' and node.get('text') == '听歌识曲'
           for node in result.iter('node')):
      screen('match-response')
      print('The service returned candidates.')
      return
    if find(result, '本地文件') is not None:
      raise RuntimeError('Recognition did not reach a match response')
    time.sleep(1)
  raise TimeoutError('No recognition response')


if __name__ == '__main__':
  try:
    check()
  except Exception:
    screen('failure')
    raise
