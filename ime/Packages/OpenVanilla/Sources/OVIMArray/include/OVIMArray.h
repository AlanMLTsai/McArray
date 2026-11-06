#ifndef ARRAY30_RUST_OVIMARRAY_H
#define ARRAY30_RUST_OVIMARRAY_H
#include "OpenVanilla.h"
#include "array30_bridge.h"
namespace OpenVanilla {
bool Array30RustIsSymbolMenu(OVEventHandlingContext* context);
void Array30RustSetShiftSide(OVEventHandlingContext* context, uint32_t side, bool enabled);
class OVIMArray : public OVInputMethod {
public:
    explicit OVIMArray(const std::string& root);
    ~OVIMArray();
    OVEventHandlingContext* createContext() override;
    const std::string identifier() const override;
    const std::string localizedName(const std::string& locale) override;
    bool initialize(OVPathInfo*, OVLoaderService*) override;
    void loadConfig(OVKeyValueMap*, OVLoaderService*) override;
    void saveConfig(OVKeyValueMap*, OVLoaderService*) override;
private:
    std::string root_;
    uint64_t data_ = 0;
    bool attempted_ = false, hint_ = true, force_ = false;
    bool punctuation_ = true, direct_punctuation_ = true;
    OVLoaderService* loader_ = nullptr;
};
}
#endif
