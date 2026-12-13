get_target_property(THL_FSS_SOURCE_DIR flutter_secure_storage_windows_plugin SOURCE_DIR)
set(THL_FSS_PATCH_DIR "${CMAKE_CURRENT_BINARY_DIR}/flutter_secure_storage_windows")
file(MAKE_DIRECTORY "${THL_FSS_PATCH_DIR}")

set(THL_FSS_SRC "${THL_FSS_SOURCE_DIR}/flutter_secure_storage_windows_plugin.cpp")
file(READ "${THL_FSS_SRC}" THL_FSS_CONTENT)
string(REPLACE "\r\n" "\n" THL_FSS_CONTENT "${THL_FSS_CONTENT}")

string(FIND "${THL_FSS_CONTENT}" "throw std::runtime_error(error);" THL_FSS_IDX)
if(THL_FSS_IDX EQUAL -1)
  message(FATAL_ERROR "The flutter_secure_storage_windows patch must be reviewed for this plugin version.")
endif()

string(REPLACE
  "#include \"flutter_secure_storage_windows_plugin.h\""
  "#include \"${THL_FSS_SOURCE_DIR}/flutter_secure_storage_windows_plugin.h\""
  THL_FSS_CONTENT "${THL_FSS_CONTENT}")
string(REPLACE
  "throw std::runtime_error(error);"
  "std::cerr << \"FlutterSecureStorage error: \" << error << std::endl; throw static_cast<DWORD>(ERROR_INTERNAL_ERROR);"
  THL_FSS_CONTENT "${THL_FSS_CONTENT}")
string(REPLACE
  "    catch (DWORD e)\n    {\n      auto str_code = this->GetErrorString(e);\n      result->Error(\"Exception encountered: \" + str_code, method);\n    }"
  "    catch (DWORD e)\n    {\n      auto str_code = this->GetErrorString(e);\n      result->Error(\"Exception encountered: \" + str_code, method);\n    }\n    catch (const std::exception& e)\n    {\n      result->Error(std::string(\"Exception encountered: \") + e.what(), method);\n    }\n    catch (...)\n    {\n      result->Error(\"Exception encountered\", method);\n    }"
  THL_FSS_CONTENT "${THL_FSS_CONTENT}")

set(THL_FSS_PATCHED "${THL_FSS_PATCH_DIR}/flutter_secure_storage_windows_plugin.cpp")
set(THL_FSS_PREV "")
if(EXISTS "${THL_FSS_PATCHED}")
  file(READ "${THL_FSS_PATCHED}" THL_FSS_PREV)
endif()
if(NOT THL_FSS_CONTENT STREQUAL THL_FSS_PREV)
  file(WRITE "${THL_FSS_PATCHED}" "${THL_FSS_CONTENT}")
endif()

get_target_property(THL_FSS_SOURCES flutter_secure_storage_windows_plugin SOURCES)
set(THL_FSS_PATCHED_SOURCES)
foreach(source IN LISTS THL_FSS_SOURCES)
  get_filename_component(name "${source}" NAME)
  if(name STREQUAL "flutter_secure_storage_windows_plugin.cpp")
    list(APPEND THL_FSS_PATCHED_SOURCES "${THL_FSS_PATCHED}")
  elseif(IS_ABSOLUTE "${source}" OR source MATCHES "^\\$<")
    list(APPEND THL_FSS_PATCHED_SOURCES "${source}")
  else()
    list(APPEND THL_FSS_PATCHED_SOURCES "${THL_FSS_SOURCE_DIR}/${source}")
  endif()
endforeach()
set_property(TARGET flutter_secure_storage_windows_plugin PROPERTY SOURCES "${THL_FSS_PATCHED_SOURCES}")
target_include_directories(flutter_secure_storage_windows_plugin BEFORE PRIVATE "${THL_FSS_PATCH_DIR}" "${THL_FSS_SOURCE_DIR}")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${THL_FSS_SRC}")
