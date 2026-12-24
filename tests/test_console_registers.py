"""Independent CON register protocol checks from DEC's register table."""
from pathlib import Path
import shutil,subprocess,tempfile,unittest
ROOT=Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp'),'Icarus required')
class ConsoleRegistersTest(unittest.TestCase):
    def test_xga_raster(self):
        with tempfile.TemporaryDirectory() as folder:
            exe=Path(folder)/'raster.vvp'
            subprocess.run(['iverilog','-g2012','-s','video_timing_tb','-o',str(exe),
                str(ROOT/'tests/ka750/video_timing_tb.sv'),str(ROOT/'fpga/mister/video_timing.sv')],
                check=True,capture_output=True,text=True,timeout=30)
            result=subprocess.run(['vvp',str(exe)],check=True,capture_output=True,text=True,timeout=30)
            self.assertIn('PASS XGA',result.stdout)

    def test_original_register_protocol(self):
        with tempfile.TemporaryDirectory() as folder:
            exe=Path(folder)/'console.vvp'
            subprocess.run(['iverilog','-g2012','-s','console_registers_tb','-o',str(exe),
                str(ROOT/'tests/ka750/console_registers_tb.sv'),
                str(ROOT/'models/ka750/ubi/console.v')],check=True,capture_output=True,text=True,timeout=30)
            result=subprocess.run(['vvp',str(exe)],check=True,capture_output=True,text=True,timeout=30)
            self.assertIn('PASS:',result.stdout)

    def test_original_timer_register_protocol(self):
        with tempfile.TemporaryDirectory() as folder:
            exe=Path(folder)/'timer.vvp'
            subprocess.run(['iverilog','-g2012','-s','timer_registers_tb','-o',str(exe),
                str(ROOT/'tests/ka750/timer_registers_tb.sv'),
                str(ROOT/'models/ka750/ubi/timer.v')],check=True,capture_output=True,text=True,timeout=30)
            result=subprocess.run(['vvp',str(exe)],check=True,capture_output=True,text=True,timeout=30)
            self.assertIn('PASS:',result.stdout)

    def test_power_fail_interrupt(self):
        with tempfile.TemporaryDirectory() as folder:
            exe=Path(folder)/'power_fail.vvp'
            subprocess.run(['iverilog','-g2012','-s','power_fail_tb','-o',str(exe),
                str(ROOT/'tests/ka750/power_fail_tb.sv'),
                str(ROOT/'models/ka750/ubi/power_fail.v')],check=True,capture_output=True,text=True,timeout=30)
            result=subprocess.run(['vvp',str(exe)],check=True,capture_output=True,text=True,timeout=30)
            self.assertIn('PASS:',result.stdout)

    def test_keyboard_fifo_and_terminal_scroll(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder);(root/'diagnostics').mkdir()
            # This protocol-only test does not inspect glyph pixels. The full
            # emu regression uses the generated real font and captures VGA.
            (root/'diagnostics/font.hex').write_text('00\n'*1024)
            (root/'diagnostics/font-hd.hex').write_text('00\n'*2048)
            exe=root/'terminal.vvp'
            subprocess.run(['iverilog','-g2012','-s','terminal_tb','-o',str(exe),
                str(ROOT/'tests/ka750/terminal_tb.sv'),str(ROOT/'fpga/mister/terminal.sv'),str(ROOT/'fpga/mister/video_snapshot.sv')],
                check=True,capture_output=True,text=True,timeout=30)
            result=subprocess.run(['vvp',str(exe)],cwd=root,check=True,capture_output=True,text=True,timeout=30)
            self.assertIn('PASS:',result.stdout)
