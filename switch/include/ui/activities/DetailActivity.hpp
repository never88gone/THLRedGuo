#pragma once

#include <atomic>
#include <memory>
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
    ~DetailActivity() override;
    brls::View* createContentView() override;

private:
    void loadDetail();
    void renderDetail();

    std::string dramaId_;
    std::string initialTitle_;
    DramaDetail detail_;
    brls::Box* rootBox_ = nullptr;
    bool reverseOrder_ = false;
    std::shared_ptr<std::atomic<bool>> alive_ = std::make_shared<std::atomic<bool>>(true);
    std::shared_ptr<std::atomic<int>> posterGen_ = std::make_shared<std::atomic<int>>(0);
};
#else
class DetailActivity {
public:
    DetailActivity(std::string, std::string) {}
};
#endif

}
