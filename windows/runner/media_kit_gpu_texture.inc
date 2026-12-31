    auto published_id = std::make_shared<std::atomic<int64_t>>(0);
    auto state = retirement_state_;
    auto texture_variant = std::make_unique<flutter::TextureVariant>(
        flutter::GpuSurfaceTexture(kFlutterDesktopGpuSurfaceTypeDxgiSharedHandle,
            [this, published_id, state](auto, auto) -> const FlutterDesktopGpuSurfaceDescriptor* {
              {
                std::lock_guard<std::mutex> state_lock(state->mutex);
                if (!state->owner_alive || destroyed_) return nullptr;
                ++state->active_callbacks;
              }
              struct CallbackScope {
                std::shared_ptr<RetirementState> s;
                ~CallbackScope() {
                  {
                    std::lock_guard<std::mutex> state_lock(s->mutex);
                    --s->active_callbacks;
                  }
                  s->cv.notify_all();
                }
              } callback_scope{state};
              std::lock_guard<std::mutex> lock(textures_mutex_);
              const auto id = published_id->load();
              if (destroyed_ || !id || id != texture_id_.load()) return nullptr;
              const auto texture = textures_.find(id);
              if (texture == textures_.end() || !surface_manager_) return nullptr;
              surface_manager_->Read();
              return texture->second.get();
            }));
