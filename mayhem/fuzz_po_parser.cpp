// libFuzzer harness: tinygettext gettext .po catalog parser bundled with STK.
#include "tinygettext/dictionary.hpp"
#include "tinygettext/log.hpp"
#include "tinygettext/po_parser.hpp"

#include <cstdint>
#include <exception>
#include <sstream>
#include <string>

static void quiet(const std::string&) {}

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
    tinygettext::Log::set_log_info_callback(quiet);
    tinygettext::Log::set_log_warning_callback(quiet);
    tinygettext::Log::set_log_error_callback(quiet);
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size == 0 || size > (1u << 20)) return -1;
    std::istringstream in(std::string(reinterpret_cast<const char*>(data), size));
    tinygettext::Dictionary dict;
    try
    {
        tinygettext::POParser::parse("fuzz.po", in, dict);
    }
    catch (const std::exception&) { return 0; }
    dict.translate("Hello");
    dict.translate_plural("file", "files", 1);
    dict.translate_plural("file", "files", 5);
    dict.translate_ctxt("menu", "Open");
    return 0;
}
