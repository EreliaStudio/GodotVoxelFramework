cmake_minimum_required(VERSION 3.25)
project(voxel_framework VERSION 0.17.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

set(GODOT_CPP_PATH "" CACHE PATH "Path to a godot-cpp checkout (or set the GODOT_CPP_PATH environment variable)")
if(NOT GODOT_CPP_PATH AND DEFINED ENV{GODOT_CPP_PATH})
	set(GODOT_CPP_PATH "$ENV{GODOT_CPP_PATH}")
endif()
if(NOT GODOT_CPP_PATH AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/thirdparty/godot-cpp/CMakeLists.txt")
	set(GODOT_CPP_PATH "${CMAKE_CURRENT_SOURCE_DIR}/thirdparty/godot-cpp")
endif()
if(NOT EXISTS "${GODOT_CPP_PATH}/CMakeLists.txt")
	message(FATAL_ERROR "godot-cpp not found. Run 'git submodule update --init --recursive' or pass -DGODOT_CPP_PATH=/path/to/godot-cpp.")
endif()
set(GODOTCPP_TARGET "editor" CACHE STRING "godot-cpp target (editor, template_debug, template_release)")
set(GODOTCPP_API_VERSION "4.8" CACHE STRING "Godot API version")
add_subdirectory("${GODOT_CPP_PATH}" "${CMAKE_BINARY_DIR}/godot-cpp" SYSTEM)

set(SRC addons/voxel_framework/src)
add_library(voxel_framework SHARED
	${SRC}/register_types.cpp
	${SRC}/content/voxel_content.cpp
	${SRC}/content/voxel_mesh.cpp
	${SRC}/content/voxel_occlusion.cpp
	${SRC}/content/voxel_mesher.cpp
	${SRC}/geometry/voxel_csg.cpp
	${SRC}/model/voxel_model.cpp
	${SRC}/world/voxel_world.cpp
	${SRC}/world/voxel_generator_native.cpp
)
target_include_directories(voxel_framework PRIVATE
	${SRC}
	${SRC}/content
	${SRC}/geometry
	${SRC}/model
	${SRC}/world
)
target_compile_features(voxel_framework PRIVATE cxx_std_23)
target_compile_options(voxel_framework PRIVATE
	$<$<CXX_COMPILER_ID:GNU,Clang>:-Wall -Wextra -Wpedantic>
	$<$<CXX_COMPILER_ID:MSVC>:/W3>
)
target_link_libraries(voxel_framework PRIVATE godot-cpp)

get_target_property(GODOTCPP_SUFFIX godot-cpp GODOTCPP_SUFFIX)
get_target_property(GODOTCPP_SYMBOL_VISIBILITY godot-cpp CXX_VISIBILITY_PRESET)
set_target_properties(voxel_framework PROPERTIES
	OUTPUT_NAME "voxel_framework${GODOTCPP_SUFFIX}"
	PREFIX "lib"
	LIBRARY_OUTPUT_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/addons/voxel_framework/bin"
	RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/addons/voxel_framework/bin"
	CXX_VISIBILITY_PRESET "${GODOTCPP_SYMBOL_VISIBILITY}"
	POSITION_INDEPENDENT_CODE ON
)
