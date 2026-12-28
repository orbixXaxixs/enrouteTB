#
# Unit tests
#
# Each test compiles the sources that it tests directly, instead of linking the
# app or a library. This keeps the tested classes honest: a class that reaches
# for GlobalObject, or for another part of the app, stops linking here.
#
# Run the tests with "ctest --test-dir <build directory> --output-on-failure".
#

find_program(NODE_EXECUTABLE NAMES node nodejs)
if(NODE_EXECUTABLE)
    execute_process(COMMAND ${NODE_EXECUTABLE} --version OUTPUT_VARIABLE NODE_VERSION OUTPUT_STRIP_TRAILING_WHITESPACE)
    if(NODE_VERSION MATCHES "^v([0-9]+)" AND CMAKE_MATCH_1 GREATER_EQUAL 18)
        add_test(NAME FlightPlanning COMMAND ${NODE_EXECUTABLE} --test ${CMAKE_CURRENT_SOURCE_DIR}/flight-planning.test.cjs)
        add_test(NAME RunwayPerformance COMMAND ${NODE_EXECUTABLE} --test ${CMAKE_CURRENT_SOURCE_DIR}/runway-performance.test.cjs)
        add_test(NAME AltitudePerformance COMMAND ${NODE_EXECUTABLE} --test ${CMAKE_CURRENT_SOURCE_DIR}/altitude-performance.test.cjs)
        add_test(NAME VerticalRoute COMMAND ${NODE_EXECUTABLE} --test ${CMAKE_CURRENT_SOURCE_DIR}/vertical-route.test.cjs)
        add_test(NAME RouteProfile COMMAND ${NODE_EXECUTABLE} --test ${CMAKE_CURRENT_SOURCE_DIR}/route-profile.test.cjs)
        add_test(NAME RouteConflicts COMMAND ${NODE_EXECUTABLE} --test ${CMAKE_CURRENT_SOURCE_DIR}/route-conflicts.test.cjs)
        add_test(NAME LiveConflict COMMAND ${NODE_EXECUTABLE} --test ${CMAKE_CURRENT_SOURCE_DIR}/live-conflict.test.cjs)
        find_program(OBSTACLE_PYTHON NAMES python3)
        if(OBSTACLE_PYTHON)
            add_test(NAME ObstacleConverter COMMAND ${CMAKE_COMMAND} -E env PYTHON=${OBSTACLE_PYTHON} ${NODE_EXECUTABLE} --test ${CMAKE_CURRENT_SOURCE_DIR}/obstacle-converter.test.cjs)
        endif()
        add_test(NAME IconWind COMMAND ${NODE_EXECUTABLE} --test ${CMAKE_CURRENT_SOURCE_DIR}/icon-wind.test.cjs)
    endif()
endif()


# Pure QML JavaScript forecast math uses Node only as a deterministic test runner.
find_program(ENROUTE_NODE_EXECUTABLE NAMES node nodejs)
if(ENROUTE_NODE_EXECUTABLE)
    add_test(NAME WindForecastMath
        COMMAND ${ENROUTE_NODE_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tst_WindForecastMath.js)
endif()

# Direct radar projection is independently testable without Qt or HDF5.
add_executable(tst_OperaProjection tst_OperaProjection.cpp)
target_include_directories(tst_OperaProjection PRIVATE ${CMAKE_SOURCE_DIR}/src)
add_test(NAME OperaProjection COMMAND tst_OperaProjection)

add_executable(tst_PressureSource tst_PressureSource.cpp)
target_include_directories(tst_PressureSource PRIVATE ${CMAKE_SOURCE_DIR}/src)
add_test(NAME PressureSource COMMAND tst_PressureSource)

add_executable(tst_OperaRadarHistory tst_OperaRadarHistory.cpp)
target_include_directories(tst_OperaRadarHistory PRIVATE ${CMAKE_SOURCE_DIR}/src)
add_test(NAME OperaRadarHistory COMMAND tst_OperaRadarHistory)
add_executable(tst_EngineTime tst_EngineTime.cpp)
target_include_directories(tst_EngineTime PRIVATE ${CMAKE_SOURCE_DIR}/src)
add_test(NAME EngineTime COMMAND tst_EngineTime)
find_program(FLIGHTLOG_SCHEMA_PYTHON NAMES python3)
if(FLIGHTLOG_SCHEMA_PYTHON)
    add_test(NAME FlightLogSchema COMMAND ${FLIGHTLOG_SCHEMA_PYTHON} ${CMAKE_CURRENT_SOURCE_DIR}/tst_flightlog_schema.py)
endif()

find_package(Qt6 COMPONENTS Test QUIET)
if(NOT Qt6Test_FOUND)
    message(STATUS "Qt Test not found. The unit tests are not built.")
    return()
endif()

qt_add_executable(tst_FlightDetector
    tst_FlightDetector.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightSimulation.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightSimulation.h
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightDetector.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightDetector.h
)
target_include_directories(tst_FlightDetector PRIVATE ${CMAKE_SOURCE_DIR}/src)
target_link_libraries(tst_FlightDetector PRIVATE Qt6::Core Qt6::Positioning Qt6::Qml Qt6::Test)
add_test(NAME FlightDetector COMMAND tst_FlightDetector)

qt_add_executable(tst_Vereinsflieger
    tst_Vereinsflieger.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/VereinsfliegerClient.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/VereinsfliegerClient.h
    ${CMAKE_SOURCE_DIR}/src/flightlog/VereinsfliegerProtocol.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/VereinsfliegerProtocol.h
)
target_include_directories(tst_Vereinsflieger PRIVATE ${CMAKE_SOURCE_DIR}/src)
target_link_libraries(tst_Vereinsflieger PRIVATE Qt6::Core Qt6::Network Qt6::Qml Qt6::Test)
add_test(NAME Vereinsflieger COMMAND tst_Vereinsflieger)

# Flight.cpp is left out: it needs Navigation::Aircraft, and with it the app.
# The test covers what the header defines. Flight.h is not listed either: moc
# would then generate code that refers to the meta-object of the aircraft.
qt_add_executable(tst_Flight
    tst_Flight.cpp
)
target_include_directories(tst_Flight PRIVATE ${CMAKE_SOURCE_DIR}/src)
target_link_libraries(tst_Flight PRIVATE Qt6::Core Qt6::Positioning Qt6::Qml Qt6::Test)
add_test(NAME Flight COMMAND tst_Flight)

# FlightLogExportJSON uses the class Flight, but only what the header defines.
# Flight.cpp is left out, as above.
qt_add_executable(tst_FlightLogExportJSON
    tst_FlightLogExportJSON.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightLogExportJSON.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightLogExportJSON.h
)
target_include_directories(tst_FlightLogExportJSON PRIVATE ${CMAKE_SOURCE_DIR}/src)
target_link_libraries(tst_FlightLogExportJSON PRIVATE Qt6::Core Qt6::Positioning Qt6::Qml Qt6::Test)
add_test(NAME FlightLogExportJSON COMMAND tst_FlightLogExportJSON)

# The same holds for FlightLogExportForeFlight.
qt_add_executable(tst_FlightLogExportForeFlight
    tst_FlightLogExportForeFlight.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightLogExportForeFlight.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightLogExportForeFlight.h
)
target_include_directories(tst_FlightLogExportForeFlight PRIVATE ${CMAKE_SOURCE_DIR}/src)
target_link_libraries(tst_FlightLogExportForeFlight PRIVATE Qt6::Core Qt6::Positioning Qt6::Qml Qt6::Test)
add_test(NAME FlightLogExportForeFlight COMMAND tst_FlightLogExportForeFlight)

qt_add_executable(tst_FlightSession
    tst_FlightSession.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightDetector.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightDetector.h
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightLogExportJSON.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightLogExportJSON.h
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightRecorder.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightRecorder.h
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightSession.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightSession.h
)
target_include_directories(tst_FlightSession PRIVATE ${CMAKE_SOURCE_DIR}/src)
target_link_libraries(tst_FlightSession PRIVATE Qt6::Core Qt6::Positioning Qt6::Qml Qt6::Test)
add_test(NAME FlightSession COMMAND tst_FlightSession)

# As for FlightLogExportJSON: the class Flight, without Flight.cpp
qt_add_executable(tst_FlightEdit
    tst_FlightEdit.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightEdit.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightEdit.h
)
target_include_directories(tst_FlightEdit PRIVATE ${CMAKE_SOURCE_DIR}/src)
target_link_libraries(tst_FlightEdit PRIVATE Qt6::Core Qt6::Positioning Qt6::Qml Qt6::Test)
add_test(NAME FlightEdit COMMAND tst_FlightEdit)

# As for FlightLogExportJSON: the class Flight, without Flight.cpp
qt_add_executable(tst_FlightRecorder
    tst_FlightRecorder.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightRecorder.cpp
    ${CMAKE_SOURCE_DIR}/src/flightlog/FlightRecorder.h
)
target_include_directories(tst_FlightRecorder PRIVATE ${CMAKE_SOURCE_DIR}/src)
target_link_libraries(tst_FlightRecorder PRIVATE Qt6::Core Qt6::Positioning Qt6::Qml Qt6::Test)
add_test(NAME FlightRecorder COMMAND tst_FlightRecorder)

# NBG additions: independent totals, GPX and replay tests.
qt_add_executable(tst_FlightLogExtras tst_FlightLogExtras.cpp)
target_include_directories(tst_FlightLogExtras PRIVATE ${CMAKE_SOURCE_DIR}/src)
target_link_libraries(tst_FlightLogExtras PRIVATE Qt6::Core Qt6::Positioning Qt6::Qml Qt6::Test)
add_test(NAME FlightLogExtras COMMAND tst_FlightLogExtras)

# Checks a patch that enroute carries for MapLibre Native, see doc/maplibre.md. Unlike
# the tests above, this one links a library: QMapLibre, which contains MapLibre Native.
# It uses internal headers of MapLibre Native, hence the include directories.
qt_add_executable(tst_MapLibreLabels
    tst_MapLibreLabels.cpp
)
target_include_directories(tst_MapLibreLabels SYSTEM PRIVATE $<TARGET_PROPERTY:mbgl-core,INCLUDE_DIRECTORIES>)
target_link_libraries(tst_MapLibreLabels PRIVATE QMapLibre::Core Qt6::Core Qt6::Test)
add_test(NAME MapLibreLabels COMMAND tst_MapLibreLabels)


