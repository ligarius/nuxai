# Asistente de escritorio de Nuxai (ADR 0033, #182): QML con anfitrión C++.
# Qt 6 de los paquetes de Ubuntu 26.04 (qt6-base-dev, qt6-declarative-dev).
cmake_minimum_required(VERSION 3.28)
project(nuxai-asistente LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.10 REQUIRED COMPONENTS Core Network Qml Quick Test)

# Avisos como errores (docs/development/standards.md).
add_compile_options(-Wall -Wextra -Wpedantic -Werror)

add_library(nuxai-asistente-nucleo STATIC
  src/nucleo/sse.cpp
  src/nucleo/http.cpp
  src/nucleo/cliente_gateway.cpp
  src/nucleo/red_cerrada.cpp
)
target_include_directories(nuxai-asistente-nucleo PUBLIC src)
target_link_libraries(nuxai-asistente-nucleo PUBLIC Qt6::Core Qt6::Network Qt6::Qml)

enable_testing()
add_executable(prueba_nucleo tests/prueba_nucleo.cpp tests/gateway_falso.h)
target_include_directories(prueba_nucleo PRIVATE tests)
target_link_libraries(prueba_nucleo PRIVATE nuxai-asistente-nucleo Qt6::Quick Qt6::Test)
add_test(NAME prueba_nucleo COMMAND prueba_nucleo)
set_tests_properties(prueba_nucleo PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
