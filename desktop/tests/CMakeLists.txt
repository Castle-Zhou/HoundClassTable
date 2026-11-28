add_executable(hound-core-test test_fixtures.cpp)
target_link_libraries(hound-core-test PRIVATE hound-core Qt6::Core)

# 测试语料在仓库 shared/fixtures/，以绝对路径传入，与 build 目录位置无关。
set(HOUND_FIXTURES_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../shared/fixtures")
target_compile_definitions(hound-core-test PRIVATE
    FIXTURES_DIR="${HOUND_FIXTURES_DIR}")

add_test(NAME fixtures COMMAND hound-core-test)

add_executable(hound-sync-test test_sync.cpp)
target_link_libraries(hound-sync-test PRIVATE hound-core Qt6::Core Qt6::Network)
add_test(NAME sync COMMAND hound-sync-test)

add_executable(hound-week-test test_week_number.cpp)
target_link_libraries(hound-week-test PRIVATE hound-core Qt6::Core)
add_test(NAME week-number COMMAND hound-week-test)
