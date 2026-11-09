// libFuzzer harness: STK network message parsing (NetworkString / BareNetworkString decoders).
// Input layout: byte0 = op count - 1 (low 6 bits), then that many op bytes, rest is the message payload.
#include "network/network_string.hpp"
#include "utils/vec3.hpp"

#include <cstdint>
#include <stdexcept>
#include <string>

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    // input layout: the count byte and all nops op bytes must fit; an empty payload is fed to the library
    if (size < 1 || size > (1u << 20)) return -1;
    size_t nops = (data[0] & 0x3f) + 1;
    if (size < 1 + nops) return -1;
    const uint8_t* ops = data + 1;
    const uint8_t* payload = data + 1 + nops;
    // plen may be 0: Event(ENetEvent) (src/network/event.cpp:85) builds a NetworkString from any validated peer's packet with no length check
    int plen = (int)(size - 1 - nops);

    NetworkString ns(payload, plen);
    try
    {
        for (size_t i = 0; i < nops; i++)
        {
            switch (ops[i] % 16)
            {
            case 0: ns.getUInt8(); break;
            case 1: ns.getUInt16(); break;
            case 2: ns.getUInt32(); break;
            case 3: ns.getUInt64(); break;
            case 4: ns.getInt24(); break;
            case 5: ns.getFloat(); break;
            case 6: ns.getVec3(); break;
            case 7: ns.getQuat(); break;
            case 8: { std::string s; ns.decodeString(&s);
                      BareNetworkString out; out.encodeString(s); break; }
            case 9: { irr::core::stringw w; ns.decodeStringW(&w);
                      BareNetworkString out; out.encodeString(w); break; }
            case 10: { irr::core::stringw w; ns.decodeString16(&w, 256);
                       BareNetworkString out; out.encodeString16(w, 256); break; }
            case 11: ns.getInt16(); break;
            case 12: ns.getTime(); break;
            case 13: // skip() asserts the new offset stays within the buffer (network_string.hpp:197)
                     if ((unsigned)(ops[i] >> 4) <= ns.size()) ns.skip(ops[i] >> 4); break;
            case 14: ns.getLogMessage("  "); break;
            case 15: ns.getProtocolType(); ns.isSynchronous(); break;
            }
        }
    }
    catch (const std::exception&) {}
    return 0;
}
