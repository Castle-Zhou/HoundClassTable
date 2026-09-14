add_executable(houndctl main.cpp)
target_link_libraries(houndctl PRIVATE hound-core Qt6::Core)
