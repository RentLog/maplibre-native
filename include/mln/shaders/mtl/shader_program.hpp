#pragma once

#include <mln/shaders/shader_program_base.hpp>
#include <mln/mtl/mtl_fwd.hpp>
#include <mln/mtl/vertex_attribute.hpp>

#include <Foundation/NSSharedPtr.hpp>

#include <atomic>
#include <memory>
#include <optional>
#include <string>
#include <unordered_map>

namespace mln {
namespace shaders {

struct AttributeInfo {
    constexpr AttributeInfo(std::size_t index_,
                            gfx::AttributeDataType dataType_,
                            std::size_t bufferIndex_,
                            std::size_t id_)
        : index(index_),
          dataType(dataType_),
          bufferIndex(bufferIndex_),
          id(id_) {}
    std::size_t index;
    gfx::AttributeDataType dataType;
    std::size_t bufferIndex;
    std::size_t id;
};

struct TextureInfo {
    constexpr TextureInfo(std::size_t index_, std::size_t id_)
        : index(index_),
          id(id_) {}
    std::size_t index;
    std::size_t id;
};

} // namespace shaders
namespace mtl {
class RenderableResource;
class RendererBackend;
class ShaderProgram;
using UniqueShaderProgram = std::unique_ptr<ShaderProgram>;

class ShaderProgram final : public gfx::ShaderProgramBase {
public:
    /// The functions of a library compiled off the render thread. The completion handler writes them
    /// before it sets `ready`, and the render thread reads them only after. No vertex function means
    /// that the compile failed.
    struct PendingFunctions {
        MTLFunctionPtr vertex;
        MTLFunctionPtr fragment;
        std::atomic<bool> ready{false};
    };

    /// How many more times a library or a pipeline that failed off the render thread is tried.
    static constexpr int asyncRetries = 2;

    ShaderProgram(std::string name,
                  RendererBackend& backend,
                  MTLFunctionPtr vertexFunction,
                  MTLFunctionPtr fragmentFunction);
    /// A program whose library is still compiling, and whose pipelines are built off the render thread too.
    ShaderProgram(std::string name, RendererBackend& backend, std::shared_ptr<const PendingFunctions>);
    ~ShaderProgram() noexcept override;

    static constexpr std::string_view Name{"GenericMTLShader"};
    const std::string_view typeName() const noexcept override { return Name; }

    MTLRenderPipelineStatePtr getRenderPipelineState(const gfx::Renderable&,
                                                     const MTLVertexDescriptorPtr&,
                                                     const gfx::ColorMode& colorMode,
                                                     const std::optional<std::size_t> reuseHash) const;

    /// Whether `getRenderPipelineState` returned nothing because the library or the pipeline is not ready yet,
    /// rather than because it failed.
    bool isPending(std::size_t reuseHash) const;

    std::optional<size_t> getSamplerLocation(const size_t id) const override;

    const gfx::VertexAttributeArray& getVertexAttributes() const override { return vertexAttributes; }

    const gfx::VertexAttributeArray& getInstanceAttributes() const override { return instanceAttributes; }

    void initVertexAttribute(const shaders::AttributeInfo&);
    void initInstanceAttribute(const shaders::AttributeInfo&);
    void initTexture(const shaders::TextureInfo&);

protected:
    std::string shaderName;
    RendererBackend& backend;
    mutable MTLFunctionPtr vertexFunction;
    mutable MTLFunctionPtr fragmentFunction;
    VertexAttributeArray vertexAttributes;
    VertexAttributeArray instanceAttributes;
    std::array<std::optional<size_t>, shaders::maxTextureCountPerShader> textureBindings;

    mutable mln::unordered_map<std::size_t, MTLRenderPipelineStatePtr> renderPipelineStateCache;

private:
    /// As `PendingFunctions`, for a pipeline.
    struct PendingPipeline {
        MTLRenderPipelineStatePtr state;
        std::atomic<bool> ready{false};
    };

    /// Take the compiled functions once they are there; false while the library is compiling.
    bool adoptFunctions() const;

    const bool async = false;
    mutable std::shared_ptr<const PendingFunctions> pendingFunctions;
    mutable mln::unordered_map<std::size_t, std::shared_ptr<const PendingPipeline>> pendingPipelines;
};

} // namespace mtl
} // namespace mln
