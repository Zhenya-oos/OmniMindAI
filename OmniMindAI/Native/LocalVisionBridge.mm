#import "LocalVisionBridge.h"
#import <ImageIO/ImageIO.h>
#import <CoreGraphics/CoreGraphics.h>
#import <mach/mach.h>
#import <os/proc.h>
#include <chrono>
#include <vector>
#include <memory>
#include <string>
#include <cstring>
#include <algorithm>

// Build against the SAME binary target shipped by LLM.swift. Some revisions
// omit mtmd from the Apple framework. In those builds the UI fails closed.
#if __has_include(<llama/llama.h>) && __has_include(<llama/mtmd.h>) && __has_include(<llama/mtmd-helper.h>)
#include <llama/llama.h>
#include <llama/mtmd.h>
#include <llama/mtmd-helper.h>
#define OMNI_HAS_MTMD 1
#elif __has_include("llama.h") && __has_include("mtmd.h") && __has_include("mtmd-helper.h")
#include "llama.h"
#include "mtmd.h"
#include "mtmd-helper.h"
#define OMNI_HAS_MTMD 1
#else
#define OMNI_HAS_MTMD 0
#endif

#if OMNI_HAS_MTMD
// Use the very same Jinja renderer as the local Swift package. The model
// supplies the dialog format. libmtmd supplies the visual token boundaries.
#include "../../Vendor/LLM/Sources/LlamaChat/include/llama_chat_wrapper.h"
#include "../../Vendor/LLM/Sources/LlamaChat/vendor/nlohmann/json.hpp"

static std::string visionPrompt(const llama_model *model, const mtmd_context *vision, std::string question) {
    const char *tmpl = llama_model_chat_template(model, nullptr);
    const char *tag = mtmd_get_marker(vision);
    if (!tmpl || !*tmpl || !tag || !*tag) return {};
    std::string marker(tag);
    size_t i;
    while ((i = question.find(marker)) != std::string::npos) question.replace(i, marker.size(), " ");
    std::string body = marker + "\n" + question;
    std::string rendered;
    std::unique_ptr<llm_chat_session, decltype(&llm_chat_session_free)> session(
        llm_chat_session_create(model), llm_chat_session_free);
    if (session) {
        auto messages = nlohmann::json::array({{{"role", "user"}, {"content", body}}}).dump();
        std::unique_ptr<char, decltype(&llm_chat_string_free)> raw(
            llm_chat_render(session.get(), messages.c_str(), nullptr, true, false), llm_chat_string_free);
        if (raw) {
            auto result = nlohmann::json::parse(raw.get(), nullptr, false);
            if (result.is_object() && result.contains("prompt") && result["prompt"].is_string())
                rendered = result["prompt"].get<std::string>();
        }
    }
    if (rendered.empty()) {
        llama_chat_message turn{"user", body.c_str()};
        std::vector<char> buf(body.size() + 8192);
        int n = llama_chat_apply_template(tmpl, &turn, 1, true, buf.data(), (int32_t)buf.size());
        if (n <= 0 || (size_t)n > buf.size()) return {};
        rendered.assign(buf.data(), n);
    }
    auto pos = rendered.find(marker);
    if (pos == std::string::npos || rendered.find(marker, pos + marker.size()) != std::string::npos) return {};
    return rendered;
}

static bool visionAddSpecial(const llama_model *model, const std::string &text) {
    auto vocab = llama_model_get_vocab(model);
    auto bos = llama_vocab_bos(vocab);
    if (bos < 0 || !llama_vocab_get_add_bos(vocab)) return false;
    auto prefix = llama_vocab_get_text(vocab, bos);
    return !prefix || !*prefix || text.rfind(prefix, 0) != 0;
}

// mtmd_input_text gained text_len in newer llama.cpp versions.
template<typename T> static auto setTextLength(T &v, size_t n, int) -> decltype(v.text_len = n, void()) { v.text_len = n; }
template<typename T> static void setTextLength(T &, size_t, long) {}

static mtmd_bitmap *bitmapFromData(NSData *data, BOOL economy) {
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, nullptr);
    if (!src) return nullptr;
    NSDictionary *options = @{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                              (__bridge id)kCGImageSourceCreateThumbnailWithTransform:@YES,
                              (__bridge id)kCGImageSourceThumbnailMaxPixelSize:@(economy ? 512 : 768)};
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)options);
    CFRelease(src);
    if (!image) return nullptr;
    size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    if (!w || !h || w > 768 || h > 768) { CGImageRelease(image); return nullptr; }
    std::vector<uint8_t> rgba(w*h*4), rgb(w*h*3);
    CGColorSpaceRef color = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(rgba.data(), w, h, 8, w*4, color, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(color);
    if (!ctx) { CGImageRelease(image); return nullptr; }
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
    CGContextFillRect(ctx, CGRectMake(0,0,w,h));
    CGContextDrawImage(ctx, CGRectMake(0,0,w,h), image);
    CGContextRelease(ctx); CGImageRelease(image);
    for (size_t i=0;i<w*h;i++) { rgb[3*i]=rgba[4*i]; rgb[3*i+1]=rgba[4*i+1]; rgb[3*i+2]=rgba[4*i+2]; }
    return mtmd_bitmap_init((uint32_t)w, (uint32_t)h, rgb.data());
}
#endif

@implementation OmniLocalVisionBridge
+ (uint64_t)memoryFootprint {
    task_vm_info_data_t info = {};
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
    return info.phys_footprint;
}
+ (uint64_t)memoryResident {
    task_vm_info_data_t info = {};
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
    return info.resident_size;
}
+ (uint64_t)memoryAvailable { return os_proc_available_memory(); }
+ (BOOL)isAvailable { return OMNI_HAS_MTMD != 0; }
+ (NSString *)runWithModel:(NSString *)modelPath projector:(NSString *)projector image:(NSData *)image prompt:(NSString *)prompt economy:(BOOL)economy metrics:(void (^)(double, double, int32_t, double))metrics update:(BOOL (^)(NSString *))update cancelled:(BOOL (^)(void))cancelled {
#if OMNI_HAS_MTMD
    @autoreleasepool {
        try {
            // LLM.swift has already initialized the shared llama backend when
            // the text model was activated. Do not free its global backend here.
            if (cancelled()) return @"ERROR: Остановлено";
            using Clock = std::chrono::steady_clock;
            const auto start = Clock::now();
            auto mp = llama_model_default_params(); mp.n_gpu_layers = 99;
            std::unique_ptr<llama_model, decltype(&llama_model_free)> model(llama_model_load_from_file(modelPath.fileSystemRepresentation, mp), llama_model_free);
            if (!model) return @"ERROR: Не удалось открыть GGUF";
            if (cancelled()) return @"ERROR: Остановлено";
            auto cp = llama_context_default_params(); cp.n_ctx = 4096; cp.n_batch = 256; cp.n_ubatch = 256; cp.n_threads = 4; cp.n_threads_batch = 4;
            std::unique_ptr<llama_context, decltype(&llama_free)> context(llama_init_from_model(model.get(), cp), llama_free);
            if (!context) return @"ERROR: Не удалось выделить контекст";
            auto vp = mtmd_context_params_default(); vp.use_gpu = true; vp.n_threads = 4; vp.print_timings = false; vp.warmup = false; vp.image_max_tokens = economy ? 512 : 1024;
            std::unique_ptr<mtmd_context, decltype(&mtmd_free)> vision(mtmd_init_from_file(projector.fileSystemRepresentation, model.get(), vp), mtmd_free);
            if (!vision || !mtmd_support_vision(vision.get())) return @"ERROR: Проектор несовместим с моделью или не поддерживает зрение";
            if (cancelled()) return @"ERROR: Остановлено";
            const auto loaded = Clock::now();
            std::unique_ptr<mtmd_bitmap, decltype(&mtmd_bitmap_free)> bitmap(bitmapFromData(image, economy), mtmd_bitmap_free);
            if (!bitmap) return @"ERROR: Не удалось декодировать пиксели";
            const char *question = prompt.UTF8String;
            if (!question) return @"ERROR: Не удалось прочитать вопрос.";
            auto text = visionPrompt(model.get(), vision.get(), question);
            if (text.empty()) return @"ERROR: В GGUF отсутствует совместимый шаблон чата для изображения. Выберите инструкционную версию модели.";
            mtmd_input_text input{}; input.text = text.c_str(); setTextLength(input, text.size(), 0);
            input.add_special = visionAddSpecial(model.get(), text); input.parse_special = true;
            const mtmd_bitmap *bitmaps[] = {bitmap.get()};
            std::unique_ptr<mtmd_input_chunks, decltype(&mtmd_input_chunks_free)> chunks(mtmd_input_chunks_init(), mtmd_input_chunks_free);
            if (!chunks || mtmd_tokenize(vision.get(), chunks.get(), &input, bitmaps, 1) != 0) return @"ERROR: Не удалось подготовить мультимодальный запрос";
            size_t imageCount = 0;
            for (size_t j = 0; j < mtmd_input_chunks_size(chunks.get()); ++j) {
                auto chunk = mtmd_input_chunks_get(chunks.get(), j);
                if (chunk && mtmd_input_chunk_get_type(chunk) == MTMD_INPUT_CHUNK_TYPE_IMAGE &&
                    mtmd_input_chunk_get_n_tokens(chunk) > 0) ++imageCount;
            }
            if (imageCount != 1) return @"ERROR: Проектор не подготовил изображение для модели.";
            if (mtmd_helper_get_n_tokens(chunks.get()) > 3000) return @"ERROR: Запрос слишком велик для локального визуального контекста";
            llama_pos past = 0;
            if (mtmd_helper_eval_chunks(vision.get(), context.get(), chunks.get(), 0, 0, 256, true, &past) != 0) return @"ERROR: Не удалось вычислить визуальные эмбеддинги";
            if (cancelled()) return @"ERROR: Остановлено";
            const auto evaluated = Clock::now();
            double loading = std::chrono::duration<double>(loaded-start).count();
            double processing = std::chrono::duration<double>(evaluated-loaded).count();
            metrics(loading, processing, 0, 0);
            const bool mrope = mtmd_decode_use_mrope(vision.get());
            chunks.reset();
            bitmap.reset();
            vision.reset();
            const llama_vocab *vocab = llama_model_get_vocab(model.get());
            std::unique_ptr<llama_sampler, decltype(&llama_sampler_free)> sampler(llama_sampler_chain_init(llama_sampler_chain_default_params()), llama_sampler_free);
            if (!sampler) return @"ERROR: Не удалось подготовить генерацию";
            llama_sampler_chain_add(sampler.get(), llama_sampler_init_top_k(40));
            llama_sampler_chain_add(sampler.get(), llama_sampler_init_top_p(0.9f,1));
            llama_sampler_chain_add(sampler.get(), llama_sampler_init_temp(0.2f));
            llama_sampler_chain_add(sampler.get(), llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
            std::string result;
            int32_t produced = 0;
            auto firstToken = std::chrono::steady_clock::now(), lastToken = firstToken;
            NSString *last = @"";
            for (int i=0; i<768 && past+i<4095 && !cancelled(); i++) {
                llama_token token = llama_sampler_sample(sampler.get(), context.get(), -1);
                if (llama_vocab_is_eog(vocab, token)) break;
                lastToken = std::chrono::steady_clock::now();
                if (++produced == 1) firstToken = lastToken;
                char piece[256]; int n = llama_token_to_piece(vocab, token, piece, sizeof(piece), 0, false);
                if (n < 0) {
                    std::vector<char> big(-n);
                    n = llama_token_to_piece(vocab, token, big.data(), (int)big.size(), 0, false);
                    if (n > 0) result.append(big.data(), n);
                } else if (n > 0) result.append(piece,n);
                // UTF-8 token pieces can split a character; only publish a
                // complete valid snapshot. No replacement characters per token.
                NSString *valid = [[NSString alloc] initWithBytes:result.data() length:result.size() encoding:NSUTF8StringEncoding];
                if (valid) { last = valid; if (!update(valid)) break; }
                auto batch = llama_batch_get_one(&token, 1);
                llama_pos positions[4] = {past+i, past+i, past+i, past+i};
                if (mrope) batch.pos = positions;
                if (llama_decode(context.get(), batch) != 0) return @"ERROR: Сбой локальной генерации";
            }
            metrics(loading, processing, produced, std::chrono::duration<double>(lastToken-firstToken).count());
            return last.length ? last : @"ERROR: Модель не вернула текст";
        } catch (...) { return @"ERROR: Ошибка локального мультимодального движка"; }
    }
#else
    return @"ERROR: В этой сборке LLM.swift не экспортирует mtmd. Требуется совместимая llama.xcframework.";
#endif
}
@end
