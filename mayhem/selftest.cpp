// Known-answer oracle for mayhem/test.sh: drives the same STK code the fuzz targets cover
// (network message decoding, XMLNode over the Irrlicht XML reader, tinygettext PO parsing)
// on fixed inputs and prints one "KAT <name> <value>" line per observation.
#include "io/xml_node.hpp"
#include "network/network_string.hpp"
#include "tinygettext/dictionary.hpp"
#include "tinygettext/log.hpp"
#include "tinygettext/po_parser.hpp"
#include "utils/vec3.hpp"

#include <IReadFile.h>
#include <IXMLReader.h>

#include <cstdio>
#include <cstring>
#include <sstream>
#include <stdexcept>
#include <string>

namespace irr { namespace io {
IReadFile* createMemoryReadFile(void* memory, long size, const path& fileName, bool deleteMemoryWhenDropped);
IXMLReader* createIXMLReader(IReadFile* file);
} }

static void quiet(const std::string&) {}

static void network()
{
    const uint8_t msg[] = {0x85, 0x12, 0x34, 0x56, 0x78, 0xff, 0x00, 0x00, 0x3f, 0x80, 0x00, 0x00,
                           0x00, 0x00, 0x00, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08};
    NetworkString ns(msg, (int)sizeof(msg));
    printf("KAT net.type %d sync %d\n", (int)ns.getProtocolType(), (int)ns.isSynchronous());
    printf("KAT net.u32 0x%08x\n", ns.getUInt32());
    printf("KAT net.i24 %d\n", ns.getInt24());
    printf("KAT net.float %.3f\n", ns.getFloat());
    printf("KAT net.u64 0x%016llx\n", (unsigned long long)ns.getUInt64());
    printf("KAT net.remaining %u\n", ns.size());

    BareNetworkString enc;
    enc.encodeString(std::string("kart"));
    printf("KAT net.enc.size %u\n", enc.getTotalSize());
    std::string dec;
    int used = enc.decodeString(&dec);
    printf("KAT net.dec %s used %d\n", dec.c_str(), used);

    BareNetworkString w16;
    w16.encodeString16(irr::core::stringw(L"abcdefg"), 4);
    irr::core::stringw out;
    int n = w16.decodeString16(&out, 4);
    printf("KAT net.s16 len %u consumed %d\n", (unsigned)out.size(), n);

    NetworkString shortmsg(msg, 3);
    shortmsg.getUInt8();
    bool threw = false;
    try { shortmsg.getUInt32(); } catch (const std::out_of_range&) { threw = true; }
    printf("KAT net.truncated_throws %d\n", (int)threw);
}

static void xml()
{
    const char* doc = "<root a=\"5\" f=\"1.5\" b=\"true\" s=\"hi\" v=\"1 2 3\">"
                      "<child name=\"x\"/><child name=\"y\"><leaf id=\"7\"/></child></root>";
    size_t n = strlen(doc);
    char* copy = new char[n];
    memcpy(copy, doc, n);
    irr::io::IReadFile* file = irr::io::createMemoryReadFile(copy, (long)n, "kat.xml", true);
    irr::io::IXMLReader* reader = irr::io::createIXMLReader(file);
    XMLNode root(reader);
    int a = -1; float f = 0; bool b = false; std::string s, name; Vec3 v(0, 0, 0);
    root.get("a", &a); root.get("f", &f); root.get("b", &b); root.get("s", &s); root.get("v", &v);
    printf("KAT xml.root %s children %u\n", root.getName().c_str(), root.getNumNodes());
    printf("KAT xml.attrs a=%d f=%.2f b=%d s=%s\n", a, f, (int)b, s.c_str());
    printf("KAT xml.vec %.1f %.1f %.1f\n", v.getX(), v.getY(), v.getZ());
    const XMLNode* c1 = root.getNode(1);
    c1->get("name", &name);
    int id = -1;
    c1->getNode("leaf")->get("id", &id);
    printf("KAT xml.child1 %s leaf.id=%d\n", name.c_str(), id);
    int missing = root.get("nope", &a);
    printf("KAT xml.missing_attr %d\n", missing);
    reader->drop();
    file->drop();
}

static void po()
{
    const char* text =
        "msgid \"\"\nmsgstr \"\"\n\"Content-Type: text/plain; charset=UTF-8\\n\"\n"
        "\"Plural-Forms: nplurals=2; plural=(n != 1);\\n\"\n\n"
        "msgid \"Hello\"\nmsgstr \"Bonjour\"\n\n"
        "msgid \"Cafe\"\nmsgstr \"Caf\xc3\xa9\"\n\n"
        "msgctxt \"menu\"\nmsgid \"Open\"\nmsgstr \"Ouvrir\"\n\n"
        "msgid \"file\"\nmsgid_plural \"files\"\nmsgstr[0] \"fichier\"\nmsgstr[1] \"fichiers\"\n";
    std::istringstream in(text);
    tinygettext::Dictionary dict;
    tinygettext::POParser::parse("kat.po", in, dict);
    printf("KAT po.hello %s\n", dict.translate("Hello").c_str());
    printf("KAT po.ctxt %s\n", dict.translate_ctxt("menu", "Open").c_str());
    printf("KAT po.plural1 %s\n", dict.translate_plural("file", "files", 1).c_str());
    printf("KAT po.plural5 %s\n", dict.translate_plural("file", "files", 5).c_str());
    printf("KAT po.untranslated %s\n", dict.translate("Missing").c_str());
    printf("KAT po.utf8 %s len %u\n", dict.translate("Cafe").c_str(), (unsigned)dict.translate("Cafe").size());
}

int main()
{
    tinygettext::Log::set_log_info_callback(quiet);
    tinygettext::Log::set_log_warning_callback(quiet);
    tinygettext::Log::set_log_error_callback(quiet);
    network();
    xml();
    po();
    fflush(stdout);
    return 0;
}
