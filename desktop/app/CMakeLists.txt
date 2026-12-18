add_executable(hound-app main.cpp)
target_link_libraries(hound-app PRIVATE hound-core Qt6::Widgets)

qt_add_resources(hound-app "app_resources"
    PREFIX "/"
    BASE "resources"
    FILES resources/icon.png
)
