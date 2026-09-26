from glob import glob

from setuptools import find_packages, setup

package_name = "walkr_bringup"

setup(
    name=package_name,
    version="0.1.0",
    packages=find_packages(exclude=["test"]),
    data_files=[
        ("share/ament_index/resource_index/packages", [f"resource/{package_name}"]),
        (f"share/{package_name}", ["package.xml"]),
        (f"share/{package_name}/launch", glob("launch/*.launch.py")),
        (f"share/{package_name}/config", glob("config/*.yaml")),
    ],
    install_requires=["setuptools", "pyyaml"],
    zip_safe=True,
    maintainer="Thomas Euler",
    maintainer_email="thomas.euler@uni-tuebingen.de",
    description="UDP-to-JointState bridge that visualizes the live walkr hexapod firmware feed",
    license="MIT",
    entry_points={
        "console_scripts": [
            "udp_joint_bridge = walkr_bringup.udp_joint_bridge:main",
        ],
    },
)
