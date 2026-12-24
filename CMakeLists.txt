cmake_minimum_required(VERSION 3.16)
project(PrintFlip LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()
add_compile_options(-Wall -Wextra)

find_package(PkgConfig REQUIRED)
pkg_check_modules(QPDF REQUIRED IMPORTED_TARGET libqpdf>=11)

add_library(vprint_layout STATIC layout/src/layout.cpp layout/src/pdf.cpp)
target_include_directories(vprint_layout PUBLIC layout/include)
target_link_libraries(vprint_layout PRIVATE PkgConfig::QPDF)

add_executable(vprint cli/main.cpp)
target_link_libraries(vprint PRIVATE vprint_layout)
install(TARGETS vprint)

enable_testing()
add_executable(layout_test tests/layout_test.cpp)
target_link_libraries(layout_test PRIVATE vprint_layout)
add_test(NAME geometry COMMAND layout_test)

# Renders real PDFs; needs Ghostscript, poppler-utils and Python with Pillow.
find_package(Python3 COMPONENTS Interpreter)
foreach(case nup single rotated poster poster_size duplex duplex_margins duplex_edges saving saving_pairs interrupted
        printing annotations errors)
  add_test(NAME cli_${case}
    COMMAND Python3::Interpreter ${CMAKE_SOURCE_DIR}/tests/cli_test.py $<TARGET_FILE:vprint> ${case})
endforeach()
