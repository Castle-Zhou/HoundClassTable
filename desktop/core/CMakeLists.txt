add_library(hound-core STATIC
    jsonc.cpp
    jsonc.h
    schedule.cpp
    schedule.h
    schedule_file.cpp
    schedule_file.h
    sync.cpp
    sync.h
)

target_link_libraries(hound-core PUBLIC Qt6::Core Qt6::Network)
target_include_directories(hound-core PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
