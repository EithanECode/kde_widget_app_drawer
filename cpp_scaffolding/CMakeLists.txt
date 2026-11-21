cmake_minimum_required(VERSION 3.20)
project(backgrounddrawer_sni VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui DBus Qml Quick)

qt_add_qml_module(backgrounddrawer_sni
    URI "org.custom.backgrounddrawer.sni"
    VERSION 1.0
    SOURCES
        snimodel.h
        snimodel.cpp
        sniplugin.h
        sniplugin.cpp
)

target_link_libraries(backgrounddrawer_sni
    PRIVATE
        Qt6::Core
        Qt6::Gui
        Qt6::DBus
        Qt6::Qml
        Qt6::Quick
)

install(TARGETS backgrounddrawer_sni
    DESTINATION ${KDE_INSTALL_QMLDIR}/org/custom/backgrounddrawer/sni
)

