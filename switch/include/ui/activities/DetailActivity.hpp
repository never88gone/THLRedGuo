#pragma once

#include <string>

#include "models/Drama.hpp"

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class DetailActivity : public brls::Activity {
public:
    DetailActivity(std::string dramaId, std::string title);
    brls::View* createContentView() override;

private:
    void loadDetail();
    void renderDetail();

    std::string dramaId_;
    std::string initialTitle_;
    DramaDetail detail_;
    brls::Box* rootBox_ = nullptr;
    bool reverseOrder_ = false;
};
#else
class DetailActivity {
public:
    DetailActivity(std::string, std::string) {}
};
#endif

}
