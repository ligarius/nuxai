# Asistente de escritorio de Nuxai (ADR 0033, #182): QML con anfitrión C++.
# Qt 6 de los paquetes de Ubuntu 26.04 (qt6-base-dev, qt6-declarative-dev).
cmake_minimum_required(VERSION 3.28)
project(nuxai-asistente VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

# La ISO compila solo el programa (-DNUXAI_PRUEBAS=OFF).
option(NUXAI_PRUEBAS "Compilar las pruebas (QTest)" ON)
find_package(Qt6 6.10 REQUIRED COMPONENTS Core Gui Network Qml Quick)

# Avisos como errores (docs/development/standards.md).
add_compile_options(-Wall -Wextra -Wpedantic -Werror)

# Núcleo sin interfaz: cliente del gateway y red cerrada para QML.
add_library(nuxai-asistente-nucleo STATIC
  src/nucleo/sse.cpp
  src/nucleo/http.cpp
  src/nucleo/cliente_gateway.cpp
  src/nucleo/red_cerrada.cpp
)
target_include_directories(nuxai-asistente-nucleo PUBLIC src)
target_link_libraries(nuxai-asistente-nucleo PUBLIC Qt6::Core Qt6::Network Qt6::Qml)

# Conversación y QML (en recursos: el QML nunca se lee de rutas escribibles).
add_library(nuxai-asistente-app STATIC src/conversacion.cpp)
target_include_directories(nuxai-asistente-app PUBLIC src)
target_link_libraries(nuxai-asistente-app PUBLIC nuxai-asistente-nucleo Qt6::Gui Qt6::Quick)
qt_add_resources(nuxai-asistente-app "qml"
  PREFIX "/qt/qml/Nuxai/Asistente"
  BASE qml
  FILES qml/Asistente.qml
)

add_executable(nuxai-asistente src/main.cpp)
target_link_libraries(nuxai-asistente PRIVATE nuxai-asistente-app)
install(TARGETS nuxai-asistente RUNTIME DESTINATION bin)

if(NOT NUXAI_PRUEBAS)
  return()
endif()
find_package(Qt6 6.10 REQUIRED COMPONENTS Test)
enable_testing()
foreach(prueba prueba_nucleo prueba_ventana)
  add_executable(${prueba} tests/${prueba}.cpp tests/gateway_falso.h)
  target_include_directories(${prueba} PRIVATE tests)
  target_link_libraries(${prueba} PRIVATE nuxai-asistente-app Qt6::Test)
  add_test(NAME ${prueba} COMMAND ${prueba})
  set_tests_properties(${prueba} PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endforeach()
