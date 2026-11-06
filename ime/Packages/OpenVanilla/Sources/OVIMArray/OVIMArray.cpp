// Rust adapter for the retained OpenVanilla module interfaces.
// OpenVanilla interface/wrapper notices remain in ThirdPartyNotices.txt and source headers.
#include "OVIMArray.h"
// The retained legacy candidate wrapper uses these unqualified standard types.
using std::string;
using std::vector;
#include "LegacyOVFrameworkWrapper.h"
#include <stdexcept>

namespace {
struct Result {
    uint64_t handle;
    explicit Result(uint64_t value): handle(value) {}
    ~Result() { a30_result_release(handle); }
    std::string text(uint32_t field) {
        A30Reply size = a30_result_copy(handle, field, nullptr, 0);
        if (size.status != A30_OK && size.status != A30_BUFFER_TOO_SMALL) throw std::runtime_error("Invalid result");
        if (size.value > 16 * 1024 * 1024) throw std::runtime_error("Oversized result");
        std::string result(size.value, '\0');
        A30Reply copy = a30_result_copy(handle, field, result.empty() ? nullptr : reinterpret_cast<uint8_t*>(&result[0]), result.size());
        if (copy.status != A30_OK || copy.value != result.size()) throw std::runtime_error("Result copy failed");
        return result;
    }
};
class Context : public OpenVanilla::OVEventHandlingContext {
    uint64_t handle_;
    uint32_t shiftSide_ = 0;
    bool splitShift_ = false;
public:
    explicit Context(uint64_t handle): handle_(handle) {}
    void setShiftSide(uint32_t side, bool enabled) { shiftSide_ = side; splitShift_ = enabled; }
    ~Context() override { a30_context_release(handle_); }
    bool isSymbolMenu() const {
        const auto reply = a30_context_is_symbol_menu(handle_);
        return reply.status == A30_OK && reply.value == 1;
    }
    void startSession(OpenVanilla::OVLoaderService*) override { a30_context_reset(handle_); }
    void stopSession(OpenVanilla::OVLoaderService*) override { a30_context_reset(handle_); }
    bool handleKey(OpenVanilla::OVKey* key, OpenVanilla::OVTextBuffer* reading,
        OpenVanilla::OVTextBuffer* composing, OpenVanilla::OVCandidateService* candidates,
        OpenVanilla::OVLoaderService* loader) override {
        try {
            uint32_t flags = (key->isShiftPressed() ? A30_SHIFT : 0) | (key->isCapsLockOn() ? A30_CAPS : 0)
                | (key->isCtrlPressed() ? A30_CONTROL : 0) | (key->isAltPressed() || key->isOptPressed() ? A30_ALT : 0)
                | (key->isNumLockOn() ? A30_NUM : 0) | (key->isCommandPressed() ? A30_COMMAND : 0);
            // Non-ASCII/direct-text keys remain with the native host when idle.
            uint32_t code = key->keyCode() <= 127 ? key->keyCode() : 0;
            const uint32_t side = shiftSide_;
            const bool split = splitShift_;
            shiftSide_ = 0; splitShift_ = false;
            A30Reply reply = split ? a30_key_with_shift(handle_, code, flags, side) : a30_key(handle_, code, flags);
            if (reply.status != A30_OK) throw std::runtime_error("Input core rejected event");
            Result result(reply.value);
            A30Info info = a30_result_info(result.handle);
            if (info.status != A30_OK) throw std::runtime_error("Invalid result metadata");
            // Copy all strings before producing host side effects. Never retry a key.
            const auto pending = result.text(A30_PENDING), committed = result.text(A30_COMMITTED);
            const auto candidateText = result.text(A30_CANDIDATES), notification = result.text(A30_NOTIFICATION);
            if (info.sends) { composing->setText(committed); composing->commit(); }
            if (info.composing) { reading->setText(""); composing->setText(pending); }
            else { reading->setText(pending); composing->setText(""); }
            if (info.handled) {
                OVLegacyCandidateWrapper panel(candidates, loader);
                panel.clear();
                if (info.visible) { panel.append(candidateText.c_str()); panel.update(); panel.show(); }
                else panel.hide();
            }
            if (info.notices) composing->showToolTip(notification);
            for (uint32_t i = 0; i < info.beeps; ++i) loader->beep();
            return info.handled != 0;
        } catch (...) {
            // Discard this key once, clear the failed composition, then allow future input.
            a30_context_reset(handle_);
            reading->setText(""); composing->setText("");
            candidates->useOneDimensionalCandidatePanel()->hide();
            candidates->useOneDimensionalCandidatePanel()->candidateList()->clear();
            composing->showToolTip("行列核心已重設，請重新輸入。");
            loader->beep();
            return true;
        }
    }
};
}
namespace OpenVanilla {
bool Array30RustIsSymbolMenu(OVEventHandlingContext* context) {
    const auto array = dynamic_cast<Context*>(context);
    return array && array->isSymbolMenu();
}
void Array30RustSetShiftSide(OVEventHandlingContext* context, uint32_t side, bool enabled) {
    if (auto array = dynamic_cast<Context*>(context)) array->setShiftSide(side, enabled);
}
OVIMArray::OVIMArray(const std::string& root): root_(root) {}
OVIMArray::~OVIMArray() { if (data_) a30_data_release(data_); }
OVEventHandlingContext* OVIMArray::createContext() {
    try {
        if (!data_ && !attempted_) {
            attempted_ = true;
            const auto path = root_ + "/Array";
            A30Reply reply = a30_data_create(reinterpret_cast<const uint8_t*>(path.data()), path.size());
            if (reply.status == A30_OK) {
                data_ = reply.value;
                a30_settings_set(data_, hint_, force_);
                a30_punctuation_settings_set(data_, punctuation_, punctuation_ && direct_punctuation_);
            }
            else if (loader_) loader_->notify("行列碼表無法載入，請切回原輸入法。");
        }
        if (!data_) return nullptr;
        A30Reply reply = a30_context_create(data_);
        if (reply.status != A30_OK) return nullptr;
        try { return new Context(reply.value); }
        catch (...) { a30_context_release(reply.value); return nullptr; }
    } catch (...) { return nullptr; }
}
const std::string OVIMArray::identifier() const { return "local.array30.RustTrial.Array"; }
const std::string OVIMArray::localizedName(const std::string& locale) { return locale.find("zh") == 0 ? "行列" : "Array"; }
bool OVIMArray::initialize(OVPathInfo*, OVLoaderService* loader) { loader_ = loader; return a30_abi_version() == 1; }
void OVIMArray::loadConfig(OVKeyValueMap* config, OVLoaderService*) {
    if (config->hasKey("SpecialCodePrompt")) hint_ = config->isKeyTrue("SpecialCodePrompt");
    if (config->hasKey("QuickMode")) force_ = config->isKeyTrue("QuickMode");
    if (config->hasKey("DirectChinesePunctuation")) direct_punctuation_ = config->isKeyTrue("DirectChinesePunctuation");
    if (data_) {
        a30_settings_set(data_, hint_, force_);
        a30_punctuation_settings_set(data_, punctuation_, punctuation_ && direct_punctuation_);
    }
}
void OVIMArray::saveConfig(OVKeyValueMap* config, OVLoaderService*) {
    if (data_) { A30Reply r = a30_settings_get(data_); if (r.status == A30_OK) { hint_ = r.value & 1; force_ = r.value & 2; } }
    config->setKeyBoolValue("SpecialCodePrompt", hint_); config->setKeyBoolValue("QuickMode", force_);
    // The preferences process owns this value. A late input-session teardown
    // must not replace a newer saved choice with this module's cached setting.
    if (punctuation_ && !config->hasKey("DirectChinesePunctuation"))
        config->setKeyBoolValue("DirectChinesePunctuation", direct_punctuation_);
    if (!config->hasKey("AlphanumericKeyboardLayout")) config->setKeyStringValue("AlphanumericKeyboardLayout", "com.apple.keylayout.US");
}
}
