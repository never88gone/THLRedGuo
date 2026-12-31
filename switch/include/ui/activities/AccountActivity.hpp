#pragma once

#include <atomic>
#include <map>
#include <memory>
#include <string>

#include "core/account/AccountService.hpp"

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class AccountActivity : public brls::Activity {
public:
    ~AccountActivity() override;
    brls::View* createContentView() override;

private:
    void refresh();
    void startQrFlow();
    void startSmsFlow();

    std::shared_ptr<std::atomic<bool>> alive_ = std::make_shared<std::atomic<bool>>(true);
    std::shared_ptr<std::map<std::string, std::string>> smsCookies_ =
        std::make_shared<std::map<std::string, std::string>>();
    std::string smsPhone_;
    QrLoginTicket qrTicket_;

    brls::Label* infoLabel_ = nullptr;
    brls::Label* statusLabel_ = nullptr;
    brls::Label* pairLabel_ = nullptr;
    brls::RepeatingTimer qrPollTimer_;
    std::atomic<bool> qrPolling_{false};
};
#else
class AccountActivity {};
#endif

}
