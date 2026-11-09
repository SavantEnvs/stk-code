// libFuzzer harness: STK's XMLNode tree built from an in-memory Irrlicht XML reader.
#include "io/xml_node.hpp"
#include "utils/vec3.hpp"

#include <IReadFile.h>
#include <IXMLReader.h>

#include <cstdint>
#include <cstring>
#include <stdexcept>
#include <string>
#include <vector>

using namespace irr;

namespace irr { namespace io {
IReadFile* createMemoryReadFile(void* memory, long size, const path& fileName, bool deleteMemoryWhenDropped);
IXMLReader* createIXMLReader(IReadFile* file);
} }

static const char* const ATTRS[] = {"name", "file", "value", "id", "pos", "xyz", "color",
                                    "width", "height", "radius", "enabled", "list", "x", "y", "z"};

// Not called: XMLNode::get(attr, InterpolationArray*) documents that it exit()s on any value that is not
// "x:y" pairs, and real STK calls it only on the known interpolation attributes, not on arbitrary names.
static void walk(const XMLNode* n, int depth)
{
    std::string s; core::stringw w; int i = 0; unsigned u = 0; float f = 0; double d = 0;
    bool b = false; int64_t i64 = 0; uint16_t u16 = 0;
    core::vector3df v3; core::vector2df v2; video::SColor col; video::SColorf colf;
    Vec3 vec; std::vector<std::string> vs; std::vector<float> vf; std::vector<int> vi;
    for (const char* a : ATTRS)
    {
        n->get(a, &s); n->get(a, &w); n->get(a, &i); n->get(a, &u); n->get(a, &f);
        n->get(a, &d); n->get(a, &b); n->get(a, &i64); n->get(a, &u16);
        n->get(a, &v3); n->get(a, &v2); n->get(a, &col); n->get(a, &colf);
        n->get(a, &vec); n->get(a, &vs); n->get(a, &vf); n->get(a, &vi);
    }
    n->get(&v3);
    n->getName();
    if (depth > 64) return;
    for (unsigned k = 0; k < n->getNumNodes(); k++)
        walk(n->getNode(k), depth + 1);
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size == 0 || size > (1u << 20)) return -1;
    char* copy = new char[size];
    memcpy(copy, data, size);
    io::IReadFile* file = io::createMemoryReadFile(copy, (long)size, "fuzz.xml", true);
    io::IXMLReader* reader = io::createIXMLReader(file);
    if (reader)
    {
        try
        {
            XMLNode root(reader);
            walk(&root, 0);
        }
        catch (const std::exception&) {}
        reader->drop();
    }
    file->drop();
    return 0;
}
