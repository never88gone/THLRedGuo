#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace thl {

struct CommentItem {
    std::string id;
    std::string userId;
    std::string userName;
    std::string avatarUrl;
    std::string content;
    int64_t createdAt = 0;
    int likeCount = 0;
    int replyCount = 0;
    bool liked = false;
};

struct CommentReplyItem {
    std::string id;
    std::string userId;
    std::string userName;
    std::string replyToName;
    std::string avatarUrl;
    std::string content;
    int64_t createdAt = 0;
    int likeCount = 0;
};

struct CommentPageResult {
    std::vector<CommentItem> items;
    std::string nextCursor;
    bool hasMore = false;
    int total = 0;
};

struct CommentReplyPageResult {
    std::vector<CommentReplyItem> items;
    std::string nextCursor;
    bool hasMore = false;
};

}
