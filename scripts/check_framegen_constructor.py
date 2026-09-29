"""Reproduce missing handle initialization in the specific NTE AFME binary.

Requires unicorn and pyelftools. Runs only the constructor offline, on an object
filled with 0xa5. The one external vector::__append call is stubbed. No game
binary is modified. Addresses are pinned to the checked SHA-256, not portable
to a different SDK version. This is not a full Init/Destroy execution test.
"""
import argparse
import hashlib
import json
import struct
from elftools.elf.elffile import ELFFile
from unicorn import Uc, UC_ARCH_ARM64, UC_MODE_ARM, UC_HOOK_CODE, UC_HOOK_MEM_WRITE
from unicorn.arm64_const import UC_ARM64_REG_X0, UC_ARM64_REG_X1, UC_ARM64_REG_SP
from unicorn.arm64_const import UC_ARM64_REG_LR, UC_ARM64_REG_PC

SHA256 = "4a3b1af65a6c14dffcf28f453abf61928e79d10ea9d0523b03eba640a97a1963"
# DestroyResources return address -> (resource type, this-relative field).
FIELDS = {
    0x31F8C: ("Pipeline", 824), 0x3210C: ("Pipeline", 2024),
    0x3228C: ("PipelineLayout", 2016),
    0x32540: ("DescriptorPool", 776), 0x32570: ("DescriptorPool", 888),
    0x325A0: ("DescriptorPool", 1000), 0x325B8: ("DescriptorPool", 1072),
    0x325D0: ("DescriptorPool", 1128), 0x32660: ("DescriptorPool", 1704),
    0x32678: ("DescriptorPool", 1776), 0x32690: ("DescriptorPool", 1944),
    0x326A8: ("DescriptorSetLayout", 784), 0x326D8: ("DescriptorSetLayout", 896),
    0x326F0: ("DescriptorSetLayout", 952), 0x32738: ("DescriptorSetLayout", 1136),
    0x32768: ("DescriptorSetLayout", 1264), 0x32798: ("DescriptorSetLayout", 1568),
    0x327F8: ("DescriptorSetLayout", 1952), 0x32810: ("DescriptorSetLayout", 2008),
}


def check(path):
    with open(path, "rb") as binary:
        if hashlib.sha256(binary.read()).hexdigest() != SHA256:
            raise ValueError("Unsupported binary: SHA-256 differs; rederive addresses first")
        binary.seek(0)
        elf = ELFFile(binary)
        uc = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
        uc.mem_map(0, 0x110000)
        for segment in elf.iter_segments():
            if segment["p_type"] == "PT_LOAD":
                uc.mem_write(segment["p_vaddr"], segment.data())
    obj, stack, heap, stop = 0x200000, 0x300000, 0x400000, 0x100000
    for base in (obj, stack, heap):
        uc.mem_map(base, 0x10000)
    uc.mem_write(obj, b"\xa5" * 8192)
    uc.reg_write(UC_ARM64_REG_X0, obj)
    uc.reg_write(UC_ARM64_REG_SP, stack + 0xFF00)
    uc.reg_write(UC_ARM64_REG_LR, stop)
    written, calls = set(), []

    def write_hook(uc, access, address, size, value, data):
        if obj <= address < obj + 8192:
            written.update(range(address - obj, address - obj + size))

    def code_hook(uc, address, size, data):
        if address == 0x5A7E0:  # vector<VkFramebuffer>::__append
            vector = uc.reg_read(UC_ARM64_REG_X0)
            count = uc.reg_read(UC_ARM64_REG_X1)
            if count != 3 or vector != obj + 1920:
                raise AssertionError("Unexpected vector initialization")
            uc.mem_write(vector, struct.pack("<QQQ", heap, heap + 8 * count, heap + 8 * count))
            written.update(range(vector - obj, vector - obj + 24))
            calls.append(hex(address))
            uc.reg_write(UC_ARM64_REG_PC, uc.reg_read(UC_ARM64_REG_LR))
        elif not 0x27D0C <= address < 0x2891C:
            raise AssertionError(f"Unexpected external call {address:#x}")

    uc.hook_add(UC_HOOK_MEM_WRITE, write_hook)
    uc.hook_add(UC_HOOK_CODE, code_hook)
    uc.emu_start(0x27D0C, stop, count=100000)
    if uc.reg_read(UC_ARM64_REG_PC) != stop:
        raise AssertionError("Constructor did not return")
    result = []
    for caller, (kind, offset) in FIELDS.items():
        value = bytes(uc.mem_read(obj + offset, 8))
        count = len(set(range(offset, offset + 8)) & written)
        result.append({"return_offset": hex(caller), "type": kind,
                       "field": hex(offset), "written_bytes": count, "value": value.hex()})
        if count or value != b"\xa5" * 8:
            raise AssertionError(f"Field {offset:#x} unexpectedly initialized")
    return {"sha256": SHA256, "constructor_returned": True,
            "stubbed_calls": calls, "uninitialized_fields": result}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library")
    print(json.dumps(check(parser.parse_args().library), indent=2))
