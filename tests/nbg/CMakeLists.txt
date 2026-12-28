# Independent NBG radar and flight detector host tests; no Android or map submodules.
cmake_minimum_required(VERSION 3.21)
project(NbgHostTests LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
find_package(Qt6 6.9 REQUIRED COMPONENTS Core Positioning Qml Test)
qt_standard_project_setup()
enable_testing()
set(root "${CMAKE_CURRENT_LIST_DIR}/../..")
qt_add_executable(tst_FlightDetector
    "${root}/tests/tst_FlightDetector.cpp"
    "${root}/src/flightlog/FlightDetector.cpp"
    "${root}/src/flightlog/FlightDetector.h"
    "${root}/src/flightlog/FlightSimulation.cpp"
    "${root}/src/flightlog/FlightSimulation.h")
target_include_directories(tst_FlightDetector PRIVATE "${root}/src")
target_link_libraries(tst_FlightDetector PRIVATE Qt6::Core Qt6::Positioning Qt6::Qml Qt6::Test)
add_test(NAME FlightDetector COMMAND tst_FlightDetector)
add_executable(tst_OperaRadarHistory "${root}/tests/tst_OperaRadarHistory.cpp")
target_include_directories(tst_OperaRadarHistory PRIVATE "${root}/src")
add_test(NAME OperaRadarHistory COMMAND tst_OperaRadarHistory)

qt_add_executable(tst_AircraftProfileFiles
    "${root}/tests/tst_AircraftProfileFiles.cpp"
    "${root}/src/fileFormats/DataFileAbstract.cpp")
target_include_directories(tst_AircraftProfileFiles PRIVATE "${root}/src")
target_link_libraries(tst_AircraftProfileFiles PRIVATE Qt6::Core Qt6::Test)
add_test(NAME AircraftProfileFiles COMMAND tst_AircraftProfileFiles)

qt_add_executable(tst_UnifiedAircraft
    "${root}/tests/tst_UnifiedAircraft.cpp"
    "${root}/src/navigation/Aircraft.cpp"
    "${root}/src/navigation/Aircraft.h"
    "${root}/src/fileFormats/DataFileAbstract.cpp"
    "${root}/src/units/Distance.cpp"
    "${root}/src/units/Speed.cpp"
    "${root}/src/units/Timespan.cpp"
    "${root}/src/units/Volume.cpp"
    "${root}/src/units/VolumeFlow.cpp")
target_include_directories(tst_UnifiedAircraft PRIVATE "${root}/src")
target_link_libraries(tst_UnifiedAircraft PRIVATE Qt6::Core Qt6::Positioning Qt6::Qml Qt6::Test)
add_test(NAME UnifiedAircraft COMMAND tst_UnifiedAircraft)
