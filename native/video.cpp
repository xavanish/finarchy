// Render libmpv directly into the Qt Quick scene. The socketpair keeps the
// existing mpv JSON protocol private without launching a player window.
#include <QLocalSocket>
#include <QOpenGLContext>
#include <QOpenGLFramebufferObject>
#include <QQmlExtensionPlugin>
#include <QQuickFramebufferObject>
#include <QQuickOpenGLUtils>
#include <QQuickWindow>
#include <QScreen>
#include <QThreadPool>
#include <clocale>
#include <mpv/client.h>
#include <mpv/render_gl.h>
#include <sys/socket.h>
#include <unistd.h>
#include <memory>

using Handle = std::shared_ptr<mpv_handle>;

// The render thread can outlive the item. Signal connections disconnect
// automatically when the GUI item is destroyed.
class Frames : public QObject, public QQuickFramebufferObject::Renderer {
    Q_OBJECT
    Handle player;
    mpv_render_context *context = nullptr;
    bool attempted = false;

public:
    explicit Frames(Handle handle) : player(std::move(handle)) {}
    void swapped() {
        if (context) mpv_render_context_report_swap(context);
    }
    ~Frames() override {
        if (context) {
            mpv_render_context_set_update_callback(context, nullptr, nullptr);
            mpv_render_context_free(context);
        }
    }

    void render() override {
        if (!attempted) {
            attempted = true;
            mpv_opengl_init_params gl{
                [](void *, const char *name) -> void * {
                    return reinterpret_cast<void *>(QOpenGLContext::currentContext()->getProcAddress(name));
                }, nullptr};
            mpv_render_param init[] = {
                {MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_OPENGL)},
                {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl}, {}};
            if (!player || mpv_render_context_create(&context, player.get(), init) < 0) {
                emit failed();
                return;
            }
            mpv_render_context_set_update_callback(context, [](void *p) {
                emit static_cast<Frames *>(p)->frame();
            }, this);
            emit initialized();
        }
        if (!context) return;
        auto *buffer = framebufferObject();
        mpv_opengl_fbo fbo{int(buffer->handle()), buffer->width(), buffer->height(), 0};
        // Qt Quick samples the offscreen FBO from the top left. The usual
        // mpv flip for an on-screen OpenGL framebuffer would invert the video.
        int block = 0;
        mpv_render_param params[] = {{MPV_RENDER_PARAM_OPENGL_FBO, &fbo},
                                     {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &block}, {}};
        QQuickOpenGLUtils::resetOpenGLState();
        mpv_render_context_update(context);
        mpv_render_context_render(context, params);
        QQuickOpenGLUtils::resetOpenGLState();
    }
signals:
    void initialized();
    void frame();
    void failed();
};

class VideoSurface : public QQuickFramebufferObject {
    Q_OBJECT
    QLocalSocket ipc;
    Handle player;

public:
    VideoSurface() {
        int fd[2];
        if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, fd)) return;
        if (!ipc.setSocketDescriptor(fd[0])) {
            close(fd[0]);
            close(fd[1]);
            return;
        }
        connect(&ipc, &QLocalSocket::readyRead, this, [this] {
            while (ipc.canReadLine()) emit line(QString::fromUtf8(ipc.readLine()));
        });
        connect(&ipc, &QLocalSocket::disconnected, this, &VideoSurface::failed);
        // libmpv checks the C library locale by name even when the decimal
        // separator is already a dot. Restore the host's locale immediately.
        const QByteArray numeric(std::setlocale(LC_NUMERIC, nullptr));
        std::setlocale(LC_NUMERIC, "C");
        auto *client = mpv_create();
        std::setlocale(LC_NUMERIC, numeric.constData());
        if (!client) { close(fd[1]); return; }
        // Closing a slow network stream must not block the shell's GUI or
        // scene-graph thread. The renderer releases its reference after GL.
        Handle handle(client, [](mpv_handle *mpv) {
            QThreadPool::globalInstance()->start([mpv] { mpv_terminate_destroy(mpv); });
        });
        if (qEnvironmentVariableIsSet("FINARCHY_TEST_DIR"))
            mpv_set_option_string(client, "ao", "null");
        for (const auto &[key, value] : std::initializer_list<std::pair<const char *, const char *>>{
                 {"config","no"}, {"idle","yes"}, {"terminal","no"}, {"load-scripts","no"},
                 {"ytdl","no"}, {"autoload-files","no"}, {"sub-auto","no"},
                 {"access-references","no"}, {"resume-playback","no"},
                 {"save-position-on-quit","no"}, {"input-default-bindings","no"},
                 {"volume-max","100"}, {"sid","no"}, {"vo","libmpv"},
                 {"hwdec","auto-safe"}, {"video-sync","display-resample"}}) {
            if (mpv_set_option_string(handle.get(), key, value) < 0) {
                close(fd[1]);
                return;
            }
        }
        const auto channel = QByteArray("fd://") + QByteArray::number(fd[1]);
        if (mpv_set_option_string(handle.get(), "input-ipc-client", channel.constData()) < 0 ||
            mpv_initialize(handle.get()) < 0) {
            close(fd[1]);
            return;
        }
        player = std::move(handle);
    }
    ~VideoSurface() override {
        ipc.disconnect(this);
        ipc.abort();
    }
    Renderer *createRenderer() const override {
        auto *renderer = new Frames(player);
        connect(window(), &QQuickWindow::frameSwapped, renderer, &Frames::swapped, Qt::DirectConnection);
        connect(renderer, &Frames::frame, this, &VideoSurface::update, Qt::QueuedConnection);
        connect(renderer, &Frames::failed, this, &VideoSurface::failed, Qt::QueuedConnection);
        connect(renderer, &Frames::initialized, this, &VideoSurface::initialized, Qt::QueuedConnection);
        return renderer;
    }
    Q_INVOKABLE void write(const QString &command) { ipc.write(command.toUtf8()); }
    Q_INVOKABLE double refreshRate() const {
        return window() && window()->screen() ? window()->screen()->refreshRate() : 0;
    }
signals:
    void line(QString text);
    void initialized();
    void failed();
};

class FinarchyVideo : public QQmlExtensionPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
    void registerTypes(const char *uri) override {
        qmlRegisterType<VideoSurface>(uri, 1, 0, "VideoSurface");
    }
};

#include "video.moc"
