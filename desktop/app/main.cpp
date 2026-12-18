#include <QApplication>
#include <QIcon>
#include <QLabel>
#include <QMainWindow>

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    app.setWindowIcon(QIcon(QStringLiteral(":/icon.png")));

    QMainWindow window;
    window.setWindowTitle(QStringLiteral("HoundClassTable"));
    QLabel *placeholder = new QLabel(QStringLiteral("HoundClassTable"), &window);
    placeholder->setAlignment(Qt::AlignCenter);
    window.setCentralWidget(placeholder);
    window.resize(480, 320);
    window.show();

    return app.exec();
}
