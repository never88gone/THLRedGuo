#pragma once

#include <string>
#include <vector>

namespace thl {

struct CategoryItem {
    std::string id;
    std::string name;
};

struct RankingItem {
    std::string dramaId;
    int rank = 0;
    std::string title;
    std::string coverUrl;
    std::string heat;
    std::string trend;
    std::string remarks;
    int contentType = 0;
};

struct RankingBoard {
    std::string boardId;
    std::string title;
    std::string subTitle;
    std::vector<RankingItem> items;
};

struct RankingPageResult {
    std::vector<RankingItem> items;
    int page = 1;
    int pageCount = 0;
    bool hasMore = false;
};

}
