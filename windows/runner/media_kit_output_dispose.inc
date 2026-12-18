void VideoOutput::RetireTexture(int64_t id) {
  if (!id) return;
  auto state = retirement_state_;
  {
    std::lock_guard<std::mutex> lock(state->mutex);
    ++state->pending;
  }
  registrar_->texture_registrar()->UnregisterTexture(id, [this, id, state]() {
    {
      std::lock_guard<std::mutex> lock(state->mutex);
      if (state->owner_alive) {
        std::lock_guard<std::mutex> tex_lock(textures_mutex_);
        texture_variants_.erase(id);
        textures_.erase(id);
        pixel_buffer_textures_.erase(id);
      }
      --state->pending;
    }
    state->cv.notify_all();
  });
}

VideoOutput::~VideoOutput() {
  destroyed_ = true;
  if (render_context_) {
    mpv_render_context_set_update_callback(render_context_, nullptr, nullptr);
  }
  thread_pool_ref_->Post([]() {}).get();
  RetireTexture(texture_id_.exchange(0));
  auto state = retirement_state_;
  {
    std::unique_lock<std::mutex> lock(state->mutex);
    state->cv.wait_for(lock, std::chrono::milliseconds(1500),
                       [&state]() { return state->pending == 0; });
    state->owner_alive = false;
  }
  thread_pool_ref_->Post([this]() {
    if (surface_manager_) surface_manager_->MakeCurrent(true);
    if (render_context_) mpv_render_context_free(render_context_);
    render_context_ = nullptr;
    if (surface_manager_) surface_manager_->MakeCurrent(false);
    surface_manager_.reset();
    pixel_buffer_.reset();
  }).get();
}