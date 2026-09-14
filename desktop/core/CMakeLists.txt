add_library(hound-core STATIC
    jsonc.cpp
    jsonc.h
    schedule.cpp
    schedule.h
)

target_link_libraries(hound-core PUBLIC Qt6::Core)
target_include_directories(hound-core PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
