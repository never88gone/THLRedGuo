void VideoOutput::RetireTexture(int64_t id) {
  if (!id) return;
  auto state = retirement_state_;
  std::unique_ptr<flutter::TextureVariant> variant;
  std::unique_ptr<FlutterDesktopGpuSurfaceDescriptor> gpu_texture;
  std::unique_ptr<FlutterDesktopPixelBuffer> pixel_buffer;
  {
    std::lock_guard<std::mutex> tex_lock(textures_mutex_);
    if (auto it = texture_variants_.find(id); it != texture_variants_.end()) {
      variant = std::move(it->second);
      texture_variants_.erase(it);
    }
    if (auto it = textures_.find(id); it != textures_.end()) {
      gpu_texture = std::move(it->second);
      textures_.erase(it);
    }
    if (auto it = pixel_buffer_textures_.find(id);
        it != pixel_buffer_textures_.end()) {
      pixel_buffer = std::move(it->second);
      pixel_buffer_textures_.erase(it);
    }
  }
  {
    std::lock_guard<std::mutex> lock(state->mutex);
    ++state->pending;
    if (variant) state->retired_variants.emplace(id, std::move(variant));
    if (gpu_texture) state->retired_textures.emplace(id, std::move(gpu_texture));
    if (pixel_buffer) {
      state->retired_pixel_buffers.emplace(id, std::move(pixel_buffer));
    }
  }
  registrar_->texture_registrar()->UnregisterTexture(id, [id, state]() {
    {
      std::lock_guard<std::mutex> lock(state->mutex);
      state->retired_variants.erase(id);
      state->retired_textures.erase(id);
      state->retired_pixel_buffers.erase(id);
      if (state->pending > 0) --state->pending;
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
  auto state = retirement_state_;
  {
    std::unique_lock<std::mutex> lock(state->mutex);
    state->owner_alive = false;
    state->cv.wait(lock, [&state]() { return state->active_callbacks == 0; });
  }
  RetireTexture(texture_id_.exchange(0));
  thread_pool_ref_->Post([this]() {
    if (surface_manager_) surface_manager_->MakeCurrent(true);
    if (render_context_) mpv_render_context_free(render_context_);
    render_context_ = nullptr;
    if (surface_manager_) surface_manager_->MakeCurrent(false);
    surface_manager_.reset();
    pixel_buffer_.reset();
  }).get();
}
