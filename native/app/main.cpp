#include "AppController.hpp"

#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QSGRendererInterface>
#include <QUrl>

int main(int argc, char* argv[]) {
#if defined(MIORA_FORCE_SOFTWARE_RENDERER)
    QQuickWindow::setGraphicsApi(QSGRendererInterface::Software);
#endif
    QGuiApplication application(argc, argv);
    QCoreApplication::setOrganizationName(QStringLiteral("Bulldogshot10"));
    QCoreApplication::setApplicationName(QStringLiteral("Miora"));
    QQuickStyle::setStyle(QStringLiteral("Material"));

    AppController controller;
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("miora"), &controller);

    const QUrl main_url(QStringLiteral("qrc:/qt/qml/Miora/ui/Main.qml"));
    QObject::connect(
        &engine, &QQmlApplicationEngine::objectCreationFailed,
        &application, [] { QCoreApplication::exit(-1); },
        Qt::QueuedConnection);
    engine.load(main_url);

    if (engine.rootObjects().isEmpty()) {
        return -1;
    }
    return application.exec();
}
