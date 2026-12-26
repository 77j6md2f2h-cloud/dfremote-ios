#!/usr/bin/env python3
# 纯 Python 生成 Debian 包（避免 macOS 的 ar 生成 dpkg 不认的格式）
# 用法：make_deb.py <control文件> <data目录> <输出deb>
import os
import sys
import tarfile
import io

def tar_gz(src_path, arc_root):
    """把 src_path 目录打包成 tar.gz，条目前缀 ./<arc_root>"""
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz", format=tarfile.GNU_FORMAT) as tar:
        entries = []
        for dirpath, dirnames, filenames in os.walk(src_path):
            dirnames.sort()
            filenames.sort()
            rel = os.path.relpath(dirpath, src_path)
            entries.append(("dir", dirpath, rel))
            for fn in filenames:
                entries.append(("file", os.path.join(dirpath, fn), os.path.join(rel, fn)))
        for kind, full, rel in entries:
            if arc_root:
                name = "./" + (arc_root + "/" + rel if rel not in (".", "") else arc_root)
            else:
                name = "./" if rel in (".", "") else "./" + rel.replace(os.sep, "/")
            ti = tarfile.TarInfo(name)
            if kind == "dir":
                ti.type = tarfile.DIRTYPE
                ti.mode = 0o755
                ti.size = 0
                tar.addfile(ti)
            else:
                st = os.stat(full)
                ti.size = st.st_size
                ti.mode = 0o644
                ti.mtime = int(st.st_mtime)
                with open(full, "rb") as fh:
                    tar.addfile(ti, fh)
    return buf.getvalue()

def control_tar_gz(control_path):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz", format=tarfile.GNU_FORMAT) as tar:
        data = open(control_path, "rb").read()
        ti = tarfile.TarInfo("./control")
        ti.size = len(data)
        ti.mode = 0o644
        tar.addfile(ti, io.BytesIO(data))
    return buf.getvalue()

def ar_member(fh, name, data):
    hdr = "%-16s%-12s%-6s%-6s%-8s%-10s`\n" % (name + "/", "0", "0", "0", "100644", str(len(data)))
    assert len(hdr) == 60, len(hdr)
    fh.write(hdr.encode())
    fh.write(data)
    if len(data) % 2 == 1:
        fh.write(b"\n")

def main():
    if len(sys.argv) != 4:
        print("usage: make_deb.py <control> <datadir> <out.deb>")
        return 2
    control, datadir, out = sys.argv[1], sys.argv[2], sys.argv[3]
    # datadir 下面直接是 var/...
    data_tgz = tar_gz(datadir, "")
    ctrl_tgz = control_tar_gz(control)
    with open(out, "wb") as fh:
        fh.write(b"!<arch>\n")
        ar_member(fh, "debian-binary", b"2.0\n")
        ar_member(fh, "control.tar.gz", ctrl_tgz)
        ar_member(fh, "data.tar.gz", data_tgz)
    print("wrote", out, os.path.getsize(out), "bytes")
    return 0

if __name__ == "__main__":
    sys.exit(main())
