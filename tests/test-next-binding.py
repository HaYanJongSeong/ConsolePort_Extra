"""Parse the Retail binding and exercise its actual Lua body with LuaJIT."""

from pathlib import Path
import subprocess
import xml.etree.ElementTree as ET


def main():
    repo = Path(__file__).resolve().parents[1]
    root = ET.parse(repo / "Bindings.xml").getroot()
    assert root.tag == "Bindings"
    (binding,) = root
    assert binding.tag == "Binding" and not len(binding)
    assert binding.attrib == {
        "name": "CPEQ_NEXT_CANDIDATE",
        "header": "CPEQ_SMART_EXTRA_BUTTON",
        "category": "ADDONS",
        "runOnUp": "true",
    }
    subprocess.run(
        ["luajit", "-"],
        input=f"""
local function binding(keystate)
{binding.text}
end
binding('up') -- before the addon registers its handler
local calls = 0
SlashCmdList = {{ CPSMART = function(arg)
    assert(arg == 'next')
    calls = calls + 1
end }}
binding('down'); binding(nil); assert(calls == 0)
binding('up'); assert(calls == 1)
binding('down'); binding('up'); assert(calls == 2)
""",
        text=True, check=True,
    )


if __name__ == "__main__":
    main()
