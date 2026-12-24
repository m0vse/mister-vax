"""Independent MS750 bus and MiSTer Avalon interface regressions."""
from pathlib import Path
import shutil,subprocess,tempfile,unittest
ROOT=Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp'),'Icarus required')
class CmiRamTest(unittest.TestCase):
    def simulate(self,name,sources):
        with tempfile.TemporaryDirectory() as folder:
            exe=Path(folder)/'test.vvp'
            subprocess.run(['iverilog','-g2012','-s',name,'-o',str(exe),
                str(ROOT/'tests/ka750'/f'{name}.sv')]+[str(ROOT/p) for p in sources],
                check=True,capture_output=True,text=True,timeout=30)
            result=subprocess.run(['vvp',str(exe)],check=True,capture_output=True,text=True,timeout=30)
            self.assertIn('PASS:',result.stdout)

    def test_cmi_phases_and_installed_capacity(self):
        self.simulate('cmi_ram_tb',['models/ka750/cmi/ram_slave.sv','fpga/mister/ram_size.sv'])

    def test_unibus_cmi_registers(self):
        self.simulate('ubi_registers_tb',['models/ka750/cmi/ram_slave.sv',
            'models/ka750/ubi/ubi_registers.sv','models/ka750/ubi/ubi_dma.sv'])

    def test_unibus_direct_dma_and_memory_arbitration(self):
        self.simulate('ubi_dma_tb',['models/ka750/cmi/ram_arbiter.sv',
            'models/ka750/ubi/ubi_registers.sv','models/ka750/ubi/ubi_dma.sv'])

    def test_memory_controller_csrs_and_boot_roms(self):
        self.simulate('ms750_control_tb',['models/ka750/cmi/ms750_control.sv','models/ka750/cmi/ms750_ecc.sv'])

    def test_ddram_protocol_and_byte_lanes(self):
        self.simulate('cmi_ddram_tb',['fpga/mister/cmi_ddram.sv','fpga/mister/ram_size.sv',
                                      'models/ka750/cmi/ms750_ecc.sv'])

    def test_shared_ddram_cartridge(self):
        self.simulate('tu58_ddram_tb',['fpga/mister/tu58_ddram.sv',
            'fpga/mister/ddram_mux.sv','tests/ka750/mister_ddram_model.sv'])
