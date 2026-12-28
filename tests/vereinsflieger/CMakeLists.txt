# Standalone host test project: no MapLibre, Android SDK, or app submodules.
cmake_minimum_required(VERSION 3.21)
project(VereinsfliegerHostTests LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
find_package(Qt6 6.9 REQUIRED COMPONENTS Core Network Qml Test)
qt_standard_project_setup()
enable_testing()
set(root "${CMAKE_CURRENT_LIST_DIR}/../..")
qt_add_executable(tst_Vereinsflieger
    "${root}/tests/tst_Vereinsflieger.cpp"
    "${root}/src/flightlog/VereinsfliegerClient.cpp"
    "${root}/src/flightlog/VereinsfliegerClient.h"
    "${root}/src/flightlog/VereinsfliegerProtocol.cpp"
    "${root}/src/flightlog/VereinsfliegerProtocol.h"
)
target_include_directories(tst_Vereinsflieger PRIVATE "${root}/src")
target_link_libraries(tst_Vereinsflieger PRIVATE Qt6::Core Qt6::Network Qt6::Qml Qt6::Test)
add_test(NAME Vereinsflieger COMMAND tst_Vereinsflieger)
add_executable(tst_EngineTime "${root}/tests/tst_EngineTime.cpp")
target_include_directories(tst_EngineTime PRIVATE "${root}/src")
add_test(NAME EngineTime COMMAND tst_EngineTime)
find_program(PYTHON_EXECUTABLE python3)
if(PYTHON_EXECUTABLE)
    add_test(NAME FlightLogSchema COMMAND "${PYTHON_EXECUTABLE}" "${root}/tests/tst_flightlog_schema.py")
endif()
