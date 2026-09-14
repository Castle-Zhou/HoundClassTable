#pragma once

#include <QString>

namespace hound {

// 去除 JSONC 中的 // 行注释、/* */ 块注释与尾逗号。
// 字符串（含转义）内部内容原样保留。结果可直接交给 QJsonDocument 解析。
// 失败时返回 null QString 并通过 error 输出原因（如未闭合的块注释）。
QString stripJsonc(const QString &input, QString *error = nullptr);

} // namespace hound
